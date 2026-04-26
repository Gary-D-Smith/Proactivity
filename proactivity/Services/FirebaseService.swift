//
//  FirebaseService.swift
//  proactivity
//
//  Firebase integration service for syncing with Cloud Functions
//

import Foundation
import SwiftData

// MARK: - Firebase SDK imports
import FirebaseFunctions
import FirebaseFirestore

/// Service for syncing data with Firebase backend
@Observable
@MainActor
final class FirebaseService {
    private let modelContext: ModelContext
    private var userId: String?
    // Tracks experience IDs currently being saved to prevent duplicate concurrent writes
    private var savingExperienceIDs: Set<String> = []

    // MARK: - Firestore Result Model
    struct ServerResult: Codable {
        let experienceId: String
        let experienceTitle: String
        let experienceEmoji: String
        let result: String
        let outputEmoji: String?
        let imageUrl: String?
        let generatedAt: String?
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // MARK: - Configuration

    /// Configure Firebase with the current user
    func configure(userId: String) {
        self.userId = userId
    }

    var isConfigured: Bool {
        userId != nil
    }

    // MARK: - User Registration

    /// Register user and FCM token with the server
    func registerUser(fcmToken: String, timezone: String = TimeZone.current.identifier) async throws {
        guard let userId = userId else {
            throw FirebaseServiceError.notConfigured
        }

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "fcmToken": fcmToken,
            "timezone": timezone
        ]

        do {
            _ = try await functions.httpsCallable("registerUser").call(data)
        } catch {
            print("Error registering user: \(error)")
            throw error
        }
    }

    // MARK: - Experience Sync

    /// Sync an experience to Firestore
    func syncExperience(_ experience: Experience) async throws {
        // Decode trigger config from experience
        guard let triggerData = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
            throw FirebaseServiceError.invalidData
        }

        // Convert to server format
        let triggerConfig = convertTriggerSpec(triggerData)

        // Decode flow metadata
        let flowSpec = try? JSONDecoder().decode(FlowSpec.self, from: experience.flowJSON)
        let contextDeps = flowSpec?.contextDependencies ?? []
        let needsWebSearch = flowSpec?.needsWebSearch ?? false
        let outputLength = flowSpec?.outputLength ?? "medium"

        // Decode widget type from outputSpecsJSON
        let outputSpec = try? JSONDecoder().decode(OutputSpec.self, from: experience.outputSpecsJSON)
        var outputSpecMap: [String: Any] = ["style": outputSpec?.theme ?? "basic"]
        if let widget = outputSpec?.widget {
            outputSpecMap["widget"] = widget
        }

        let functions = Functions.functions()
        var data: [String: Any] = [
            "experienceId": experience.experience_ID.uuidString,
            "title": experience.title,
            "description": experience.descrip,
            "emoji": experience.img,
            "prompt": decodeFlowPrompt(experience.flowJSON),
            "triggerConfig": triggerConfig,
            "contextDependencies": contextDeps,
            "needsWebSearch": needsWebSearch,
            "outputLength": outputLength,
            "outputSpec": outputSpecMap
        ]
        if let sample = experience.sampleOutput {
            data["sampleOutput"] = sample
        }

        do {
            _ = try await functions.httpsCallable("syncExperience").call(data)
        } catch {
            print("Error syncing experience: \(error)")
            throw error
        }
    }

    /// Update enabled experiences on server
    func updateEnabledExperiences(_ experienceIds: [UUID]) async throws {
        guard let userId = userId else {
            print("[FirebaseService] ERROR: userId not configured, cannot update enabled experiences")
            throw FirebaseServiceError.notConfigured
        }

        let idStrings = experienceIds.map { $0.uuidString }

        print("[FirebaseService] Calling updateEnabledExperiences for user \(userId)")
        print("[FirebaseService] Experience IDs: \(idStrings)")

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "enabledExperienceIds": idStrings
        ]

        do {
            _ = try await functions.httpsCallable("updateEnabledExperiences").call(data)
            print("[FirebaseService] Successfully updated enabled experiences on server")
        } catch {
            print("[FirebaseService] ERROR updating enabled experiences: \(error)")
            throw error
        }
    }

    // MARK: - Trigger Scheduling (Cloud Tasks)

    /// Schedule an experience trigger using Cloud Tasks
    /// Called when user enables a scheduled/interval experience
    func scheduleExperienceTrigger(experienceId: String, intervalMinutes: Int) async throws {
        guard let userId = userId else {
            print("[FirebaseService] ERROR: userId not configured, cannot schedule trigger")
            throw FirebaseServiceError.notConfigured
        }

        print("[FirebaseService] Scheduling trigger for experience \(experienceId) every \(intervalMinutes) minutes")

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "experienceId": experienceId,
            "intervalMinutes": intervalMinutes
        ]

        do {
            _ = try await functions.httpsCallable("scheduleExperienceTrigger").call(data)
            print("[FirebaseService] Successfully scheduled experience trigger")
        } catch {
            print("[FirebaseService] ERROR scheduling experience trigger: \(error)")
            throw error
        }
    }

    /// Cancel a scheduled experience trigger
    /// Called when user disables a scheduled/interval experience
    func cancelExperienceTrigger(experienceId: String) async throws {
        guard let userId = userId else {
            print("[FirebaseService] ERROR: userId not configured, cannot cancel trigger")
            throw FirebaseServiceError.notConfigured
        }

        print("[FirebaseService] Cancelling trigger for experience \(experienceId)")

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "experienceId": experienceId
        ]

        do {
            _ = try await functions.httpsCallable("cancelExperienceTrigger").call(data)
            print("[FirebaseService] Successfully cancelled experience trigger")
        } catch {
            print("[FirebaseService] ERROR cancelling experience trigger: \(error)")
            throw error
        }
    }

    /// Run an enabled experience immediately (server-side)
    /// Uses the same backend execution path as scheduled runs.
    func runExperienceNow(experienceId: String) async throws {
        guard let userId = userId else {
            print("[FirebaseService] ERROR: userId not configured, cannot run experience now")
            throw FirebaseServiceError.notConfigured
        }

        print("[FirebaseService] Running experience now: \(experienceId)")

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "experienceId": experienceId
        ]

        do {
            _ = try await functions.httpsCallable("runExperienceNow").call(data)
            print("[FirebaseService] Successfully triggered immediate run")
        } catch {
            print("[FirebaseService] ERROR running experience now: \(error)")
            throw error
        }
    }

    // MARK: - Image Refresh

    /// Ask the server to re-run image search for an experience whose Storage file has expired.
    /// Returns the new Storage path on success, or nil if no image was found.
    @discardableResult
    func refreshExperienceImage(experienceId: String) async throws -> String? {
        guard let userId = userId else { throw FirebaseServiceError.notConfigured }
        let functions = Functions.functions()
        let data: [String: Any] = ["userId": userId, "experienceId": experienceId]
        let result = try await functions.httpsCallable("refreshExperienceImage").call(data)
        guard let responseData = result.data as? [String: Any] else { return nil }
        return responseData["imagePath"] as? String
    }

    // MARK: - Fetch Results

    /// Fetch latest results from server and update local database
    func fetchLatestResults() async throws -> [ServerResult] {
        guard let userId = userId else {
            throw FirebaseServiceError.notConfigured
        }

        let functions = Functions.functions()
        let data: [String: Any] = ["userId": userId]

        do {
            let result = try await functions.httpsCallable("getLatestResults").call(data)

            guard let responseData = result.data as? [String: Any],
                  let resultsArray = responseData["results"] as? [[String: Any]] else {
                throw FirebaseServiceError.invalidResponse
            }

            // Parse results
            var serverResults: [ServerResult] = []
            for item in resultsArray {
                if let jsonData = try? JSONSerialization.data(withJSONObject: item),
                   let serverResult = try? JSONDecoder().decode(ServerResult.self, from: jsonData) {
                    serverResults.append(serverResult)
                }
            }

            // Update local FlowHistory
            await saveResultsToLocalDatabase(serverResults)

            return serverResults
        } catch {
            print("Error fetching latest results: \(error)")
            throw error
        }
    }

    // MARK: - Local Database Sync

    /// Save server results to local SwiftData and sync to widget
    private func saveResultsToLocalDatabase(_ results: [ServerResult]) async {
        let flowHistoryService = FlowHistoryService(modelContext: modelContext)
        var newEntriesCreated = 0
        
        let localUser = (try? modelContext.fetch(FetchDescriptor<User>())).flatMap { $0.first }
        guard let userUUID = localUser?.userID else {
            print("[FirebaseService] ERROR: No local user found, cannot save results")
            return
        }

        for result in results {
            guard let experienceId = UUID(uuidString: result.experienceId) else { continue }

            // Parse the generatedAt timestamp from the server
            let resultTimestamp: Date
            if let generatedAt = result.generatedAt {
                // Try ISO8601 format
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: generatedAt) {
                    resultTimestamp = date
                } else {
                    // Try without fractional seconds
                    formatter.formatOptions = [.withInternetDateTime]
                    resultTimestamp = formatter.date(from: generatedAt) ?? Date()
                }
            } else {
                resultTimestamp = Date()
            }

            // Check if we already have this result (same experience, same or newer timestamp)
            let existingHistory = flowHistoryService.getHistoryForUserAndExperience(
                userID: userUUID,
                experienceID: experienceId
            )

            // Skip if we already have an entry at or after this timestamp
            if let latestEntry = existingHistory.first,
               latestEntry.timeRun >= resultTimestamp {
                continue
            }

            // Skip if another concurrent fetch is already saving this experience
            if savingExperienceIDs.contains(result.experienceId) { continue }
            savingExperienceIDs.insert(result.experienceId)

            // Strip code fences from JSON result if present
            var jsonString = result.result.trimmingCharacters(in: .whitespacesAndNewlines)
            if jsonString.hasPrefix("```") {
                jsonString = jsonString
                    .replacingOccurrences(of: "^```json?\\n?", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\n?```$", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            // Look up the experience's widget type so we preserve map/photo output correctly
            let experienceDescriptor = FetchDescriptor<Experience>(
                predicate: #Predicate { $0.experience_ID == experienceId }
            )
            let experienceWidget = (try? modelContext.fetch(experienceDescriptor).first)
                .flatMap { exp in try? JSONDecoder().decode(OutputSpec.self, from: exp.outputSpecsJSON) }
                .flatMap { $0.widget }

            // Try to preserve the raw JSON for map/photo widgets
            let outputData: Data?
            if let jsonData = jsonString.data(using: .utf8) {
                if experienceWidget == "map",
                   let mapOut = try? JSONDecoder().decode(MapOutput.self, from: jsonData),
                   !mapOut.placeName.isEmpty {
                    var finalMapOut = await flowHistoryService.resolveAndCacheMapSnapshot(for: mapOut)
                    // Cache Google Places photo if the server provided a URL
                    if let placePhotoUrl = finalMapOut.placePhotoUrl, finalMapOut.placePhotoFilename == nil {
                        if let filename = await flowHistoryService.downloadAndCacheImage(from: placePhotoUrl) {
                            finalMapOut = finalMapOut.withPlacePhoto(filename)
                        } else if let newPath = try? await refreshExperienceImage(experienceId: result.experienceId),
                                  let filename = await flowHistoryService.downloadAndCacheImage(from: newPath) {
                            finalMapOut = finalMapOut.withPlacePhoto(filename)
                        }
                    }
                    outputData = try? JSONEncoder().encode(finalMapOut)
                } else if experienceWidget == "photo",
                          let photoOut = try? JSONDecoder().decode(PhotoOutput.self, from: jsonData) {
                    print("[Photo] Decoded PhotoOutput for '\(result.experienceTitle)' — imageUrl: \(photoOut.imageUrl ?? "nil"), cachedFilename: \(photoOut.imageCacheFilename ?? "nil")")
                    var finalPhotoOut = photoOut
                    if let imageUrl = photoOut.imageUrl, photoOut.imageCacheFilename == nil {
                        print("[Photo] Downloading image from: \(imageUrl)")
                        if let cachedFilename = await flowHistoryService.downloadAndCacheImage(from: imageUrl) {
                            print("[Photo] Image cached as: \(cachedFilename)")
                            finalPhotoOut = photoOut.withCacheFilename(cachedFilename)
                        } else {
                            print("[Photo] ⚠️ Image download failed — trying fallback query then server refresh")
                            // Try imageQueryFallback as a Unsplash search before hitting the server
                            if let fallback = photoOut.imageQueryFallback,
                               let fallbackUrl = URL(string: "https://source.unsplash.com/featured/800x600/?\(fallback.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? fallback)"),
                               let cachedFilename = await flowHistoryService.downloadAndCacheImage(from: fallbackUrl.absoluteString) {
                                print("[Photo] Fallback image cached from query: \(fallback)")
                                finalPhotoOut = photoOut.withCacheFilename(cachedFilename)
                            } else if let newPath = try? await refreshExperienceImage(experienceId: result.experienceId),
                                      let cachedFilename = await flowHistoryService.downloadAndCacheImage(from: newPath) {
                                print("[Photo] Image re-fetched and cached as: \(cachedFilename)")
                                finalPhotoOut = PhotoOutput(style: finalPhotoOut.style, emoji: finalPhotoOut.emoji,
                                    message: finalPhotoOut.message, imageQuery: finalPhotoOut.imageQuery,
                                    imageQueryFallback: finalPhotoOut.imageQueryFallback,
                                    imageUrl: newPath, imageCacheFilename: cachedFilename, sources: finalPhotoOut.sources)
                            }
                        }
                    } else if photoOut.imageUrl == nil {
                        print("[Photo] ⚠️ Claude did not provide an imageUrl")
                    }
                    outputData = try? JSONEncoder().encode(finalPhotoOut)
                } else if let parsed = try? JSONDecoder().decode(BasicOutput.self, from: jsonData) {
                    let emoji = result.outputEmoji ?? parsed.emoji
                    outputData = try? JSONEncoder().encode(BasicOutput(style: "basic", emoji: emoji, message: parsed.message, sources: parsed.sources))
                } else {
                    let output = BasicOutput(style: "basic", emoji: result.outputEmoji, message: result.result)
                    outputData = try? JSONEncoder().encode(output)
                }
            } else {
                let output = BasicOutput(style: "basic", emoji: result.outputEmoji, message: result.result)
                outputData = try? JSONEncoder().encode(output)
            }

            if let outputData {
                _ = flowHistoryService.createHistoryEntry(
                    experienceID: experienceId,
                    userID: userUUID,
                    title: result.experienceTitle,
                    outputData: outputData,
                    timeRun: resultTimestamp
                )
                newEntriesCreated += 1
            }
            savingExperienceIDs.remove(result.experienceId)
        }

        if newEntriesCreated > 0 {
            // Sync to widget only if we added new entries
            flowHistoryService.syncLatestExistingHistoryToWidget()
        }
    }

    // MARK: - Fetch Experience Definitions

    /// Fetch experiences from Firestore and upsert into local SwiftData.
    /// Creates missing experiences and updates existing ones (sampleOutput, prompts, etc).
    func fetchAndApplyExperiences() async throws {
        let snapshot = try await Firestore.firestore().collection("experiences").getDocuments()
        let docs = snapshot.documents.map { $0.data() }
        guard !docs.isEmpty else { return }

        let existing = (try? modelContext.fetch(FetchDescriptor<Experience>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.experience_ID.uuidString.uppercased(), $0) })

        for doc in docs {
            guard let idString = doc["experienceId"] as? String else { continue }
            let normalizedID = idString.uppercased()

            let triggerType = doc["triggerConfig"] as? [String: Any]
            let intervalMins = triggerType?["intervalMinutes"] as? Int
            let triggerSpec = TriggerSpec(
                type: triggerType?["type"] as? String ?? "button",
                intervalMinutes: intervalMins
            )
            let flowSpec = FlowSpec(
                prompt: doc["prompt"] as? String ?? "",
                contextDependencies: doc["contextDependencies"] as? [String],
                needsWebSearch: doc["needsWebSearch"] as? Bool,
                outputLength: doc["outputLength"] as? String
            )
            let outputSpecMap = doc["outputSpec"] as? [String: Any]
            let outputSpec = OutputSpec(
                theme: outputSpecMap?["style"] as? String ?? "basic",
                widget: outputSpecMap?["widget"] as? String
            )
            let sample = doc["sampleOutput"] as? String

            if let exp = byID[normalizedID] {
                exp.title = doc["title"] as? String ?? exp.title
                exp.descrip = doc["description"] as? String ?? exp.descrip
                exp.img = doc["emoji"] as? String ?? exp.img
                exp.sampleOutput = sample
                exp.flowJSON = Data.from(flowSpec)
                exp.outputSpecsJSON = Data.from(outputSpec)
                exp.triggerJSON = Data.from(triggerSpec)
                exp.colorHex = doc["colorHex"] as? String ?? exp.colorHex
                exp.category = doc["category"] as? String ?? exp.category
                exp.updatedAt = .now
            } else if let uuid = UUID(uuidString: idString) {
                let newExp = Experience(
                    experience_ID: uuid,
                    title: doc["title"] as? String ?? "",
                    descrip: doc["description"] as? String ?? "",
                    img: doc["emoji"] as? String ?? "",
                    triggerJSON: Data.from(triggerSpec),
                    flowJSON: Data.from(flowSpec),
                    creator_ID: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
                    outputSpecsJSON: Data.from(outputSpec),
                    exampleJSON: Data.from(ExampleSpec(title: doc["title"] as? String ?? "", body: "", image: nil)),
                    category: doc["category"] as? String,
                    colorHex: doc["colorHex"] as? String ?? "#FF8F1F",
                    sampleOutput: sample
                )
                modelContext.insert(newExp)
            }
        }
        // Delete local experiences that no longer exist in Firestore
        let remoteIDs = Set(docs.compactMap { ($0["experienceId"] as? String)?.uppercased() })
        for exp in existing where !remoteIDs.contains(exp.experience_ID.uuidString.uppercased()) {
            modelContext.delete(exp)
        }

        try? modelContext.save()
        print("[Firebase] Applied \(docs.count) experiences from Firestore")
    }

    // MARK: - Helper Methods

    private func convertTriggerSpec(_ spec: TriggerSpec) -> [String: Any] {
        var config: [String: Any] = ["type": spec.type]

        switch spec.type {
        case "interval":
            config["intervalMinutes"] = spec.intervalMinutes ?? 1
        case "time":
            if let time = spec.time {
                config["cronExpression"] = time
                config["timezone"] = TimeZone.current.identifier
            }
        default:
            break // "button" type needs no additional config
        }

        return config
    }

    private func decodeFlowPrompt(_ flowJSON: Data) -> String {
        struct FlowSpec: Codable {
            let prompt: String
        }

        if let spec = try? JSONDecoder().decode(FlowSpec.self, from: flowJSON) {
            return spec.prompt
        }
        return ""
    }
}

// MARK: - Errors

enum FirebaseServiceError: Error, LocalizedError {
    case notConfigured
    case invalidData
    case invalidResponse
    case networkError(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "FirebaseService not configured with user ID"
        case .invalidData:
            return "Invalid data format"
        case .invalidResponse:
            return "Invalid response from server"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        }
    }
}

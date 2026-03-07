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

/// Service for syncing data with Firebase backend
@Observable
@MainActor
final class FirebaseService {
    private let modelContext: ModelContext
    private var userId: String?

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

        // Decode contextDependencies from flowJSON
        let contextDeps: [String]
        if let flowSpec = try? JSONDecoder().decode(FlowSpec.self, from: experience.flowJSON),
           let deps = flowSpec.contextDependencies {
            contextDeps = deps
        } else {
            contextDeps = []
        }

        let functions = Functions.functions()
        let data: [String: Any] = [
            "experienceId": experience.experience_ID.uuidString,
            "title": experience.title,
            "description": experience.descrip,
            "emoji": experience.img,
            "prompt": decodeFlowPrompt(experience.flowJSON),
            "triggerConfig": triggerConfig,
            "contextDependencies": contextDeps
        ]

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

        for result in results {
            guard let experienceId = UUID(uuidString: result.experienceId) else { continue }
            guard let userId = userId, let userUUID = UUID(uuidString: userId) else { continue }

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

            // Parse emoji and message from structured JSON result (strip code fences if present)
            let outputEmoji: String?
            let outputMessage: String
            var jsonString = result.result.trimmingCharacters(in: .whitespacesAndNewlines)
            if jsonString.hasPrefix("```") {
                jsonString = jsonString
                    .replacingOccurrences(of: "^```json?\\n?", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\n?```$", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let data = jsonString.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(BasicOutput.self, from: data) {
                outputEmoji = result.outputEmoji ?? parsed.emoji
                outputMessage = parsed.message
            } else {
                outputEmoji = result.outputEmoji
                outputMessage = result.result
            }
            let output = BasicOutput(style: "basic", emoji: outputEmoji, message: outputMessage)

            if let outputData = try? JSONEncoder().encode(output) {
                _ = flowHistoryService.createHistoryEntry(
                    experienceID: experienceId,
                    userID: userUUID,
                    title: result.experienceTitle,
                    outputData: outputData,
                    timeRun: resultTimestamp
                )
                newEntriesCreated += 1
            }
        }

        if newEntriesCreated > 0 {
            // Sync to widget only if we added new entries
            flowHistoryService.syncLatestExistingHistoryToWidget()
        }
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

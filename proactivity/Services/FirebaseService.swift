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
        let imageUrl: String?
        let generatedAt: String
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // MARK: - Configuration

    /// Configure Firebase with the current user
    func configure(userId: String) {
        self.userId = userId
        print("FirebaseService configured for user: \(userId)")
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
            let result = try await functions.httpsCallable("registerUser").call(data)
            print("User registered successfully: \(result.data)")
        } catch {
            print("Error registering user: \(error)")
            throw error
        }

        print("registerUser called - Firebase SDK not yet configured")
        print("Would register: userId=\(userId), token=\(fcmToken.prefix(20))...")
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

        let functions = Functions.functions()
        let data: [String: Any] = [
            "experienceId": experience.experience_ID.uuidString,
            "title": experience.title,
            "description": experience.descrip,
            "emoji": experience.img,
            "prompt": decodeFlowPrompt(experience.flowJSON),
            "triggerConfig": triggerConfig
        ]

        do {
            let result = try await functions.httpsCallable("syncExperience").call(data)
            print("Experience synced: \(result.data)")
        } catch {
            print("Error syncing experience: \(error)")
            throw error
        }

        print("syncExperience called - Firebase SDK not yet configured")
        print("Would sync: \(experience.title)")
    }

    /// Update enabled experiences on server
    func updateEnabledExperiences(_ experienceIds: [UUID]) async throws {
        guard let userId = userId else {
            throw FirebaseServiceError.notConfigured
        }

        let idStrings = experienceIds.map { $0.uuidString }

        let functions = Functions.functions()
        let data: [String: Any] = [
            "userId": userId,
            "enabledExperienceIds": idStrings
        ]

        do {
            let result = try await functions.httpsCallable("updateEnabledExperiences").call(data)
            print("Enabled experiences updated: \(result.data)")
        } catch {
            print("Error updating enabled experiences: \(error)")
            throw error
        }

        print("updateEnabledExperiences called - Firebase SDK not yet configured")
        print("Would update: \(idStrings.count) experiences")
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

        for result in results {
            guard let experienceId = UUID(uuidString: result.experienceId) else { continue }

            // Check if we need to get userId
            guard let userId = userId, let userUUID = UUID(uuidString: userId) else { continue }

            // Create BasicOutput format matching existing app
            let output = BasicOutput(style: "basic", message: result.result)

            if let outputData = try? JSONEncoder().encode(output) {
                _ = flowHistoryService.createHistoryEntry(
                    experienceID: experienceId,
                    userID: userUUID,
                    title: result.experienceTitle,
                    outputData: outputData
                )
            }
        }

        // Sync to widget
        flowHistoryService.syncLatestExistingHistoryToWidget()
    }

    // MARK: - Helper Methods

    private func convertTriggerSpec(_ spec: TriggerSpec) -> [String: Any] {
        var config: [String: Any] = ["type": spec.type]

        if spec.type == "interval", let _ = spec.time {
            // Parse interval from time string if present
            config["intervalMinutes"] = 1 // Default to 1 minute
        } else if spec.type == "time", let time = spec.time {
            config["cronExpression"] = time
            config["timezone"] = TimeZone.current.identifier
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

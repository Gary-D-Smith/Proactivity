//
//  WidgetDataService.swift
//  proactivityWidget
//
//  Shared service for widget data access (used by both main app and widget extension)
//

import Foundation

/// Lightweight info about an experience for the widget configuration picker
struct WidgetExperienceInfo: Codable, Identifiable {
    let id: UUID
    let title: String
    let emoji: String
}

/// Data structure for widget display
struct FlowHistoryWidgetData: Codable {
    let historyID: UUID
    let experienceID: UUID
    let experienceTitle: String
    let experienceEmoji: String
    let outputEmoji: String?       // AI-generated emoji per response; nil → show "📝"
    let outputMessage: String      // Raw markdown (not stripped)
    let timeRun: Date
}

/// Service to sync flow history data to App Group UserDefaults for widget access
/// This service is shared between the main app (writes data) and widget extension (reads data)
class WidgetDataService {
    static let shared = WidgetDataService()

    // App Group identifier - must match in both targets
    private let appGroupIdentifier = "group.io.proactivity.app"
    private let flowHistoryKey = "latestFlowHistory"
    private let availableExperiencesKey = "availableExperiences"

    private var sharedUserDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    private init() {}

    // MARK: - Global Latest (fallback for unconfigured widgets)

    /// Sync the most recent flow history entry to shared storage (called by main app)
    func syncLatestFlowHistory(
        historyID: UUID,
        experienceID: UUID,
        experienceTitle: String,
        experienceEmoji: String,
        outputEmoji: String?,
        outputMessage: String,
        timeRun: Date
    ) {
        guard let sharedDefaults = sharedUserDefaults else { return }

        let widgetData = FlowHistoryWidgetData(
            historyID: historyID,
            experienceID: experienceID,
            experienceTitle: experienceTitle,
            experienceEmoji: experienceEmoji,
            outputEmoji: outputEmoji,
            outputMessage: outputMessage,
            timeRun: timeRun
        )

        encodeAndStore(widgetData, forKey: flowHistoryKey, in: sharedDefaults)
    }

    /// Get the latest flow history from shared storage (called by widget extension)
    func getLatestFlowHistory() -> FlowHistoryWidgetData? {
        guard let sharedDefaults = sharedUserDefaults else { return nil }
        return decode(FlowHistoryWidgetData.self, forKey: flowHistoryKey, from: sharedDefaults)
    }

    // MARK: - Per-Experience Data

    /// Sync flow history for a specific experience
    func syncFlowHistoryForExperience(_ data: FlowHistoryWidgetData) {
        guard let sharedDefaults = sharedUserDefaults else { return }
        let key = "flowHistory_\(data.experienceID.uuidString)"
        encodeAndStore(data, forKey: key, in: sharedDefaults)
    }

    /// Get flow history for a specific experience
    func getFlowHistoryForExperience(_ experienceID: UUID) -> FlowHistoryWidgetData? {
        guard let sharedDefaults = sharedUserDefaults else { return nil }
        let key = "flowHistory_\(experienceID.uuidString)"
        return decode(FlowHistoryWidgetData.self, forKey: key, from: sharedDefaults)
    }

    // MARK: - Available Experiences (for widget config picker)

    /// Sync the list of available experiences so the widget config UI can show them
    func syncAvailableExperiences(_ experiences: [WidgetExperienceInfo]) {
        guard let sharedDefaults = sharedUserDefaults else { return }
        encodeAndStore(experiences, forKey: availableExperiencesKey, in: sharedDefaults)
    }

    /// Get available experiences for the widget configuration picker
    func getAvailableExperiences() -> [WidgetExperienceInfo] {
        guard let sharedDefaults = sharedUserDefaults else { return [] }
        return decode([WidgetExperienceInfo].self, forKey: availableExperiencesKey, from: sharedDefaults) ?? []
    }

    // MARK: - Helpers

    private func encodeAndStore<T: Encodable>(_ value: T, forKey key: String, in defaults: UserDefaults) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(value)
            defaults.set(data, forKey: key)
            defaults.synchronize()
        } catch {
            print("⚠️ WidgetDataService: Failed to encode for key \(key): \(error)")
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, forKey key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(type, from: data)
        } catch {
            print("⚠️ WidgetDataService: Failed to decode for key \(key): \(error)")
            return nil
        }
    }
}

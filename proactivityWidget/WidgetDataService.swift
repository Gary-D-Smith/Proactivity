//
//  WidgetDataService.swift
//  proactivityWidget
//
//  Shared service for widget data access (used by both main app and widget extension)
//

import Foundation

/// Service to sync flow history data to App Group UserDefaults for widget access
/// This service is shared between the main app (writes data) and widget extension (reads data)
class WidgetDataService {
    static let shared = WidgetDataService()

    // App Group identifier - must match in both targets
    private let appGroupIdentifier = "group.io.proactivity.app"
    private let flowHistoryKey = "latestFlowHistory"

    private var sharedUserDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    private init() {}

    /// Sync the most recent flow history entry to shared storage (called by main app)
    func syncLatestFlowHistory(
        historyID: UUID,
        experienceID: UUID,
        experienceTitle: String,
        experienceEmoji: String,
        outputMessage: String,
        timeRun: Date
    ) {
        guard let sharedDefaults = sharedUserDefaults else {
            print("⚠️ WidgetDataService: Failed to access App Group UserDefaults")
            return
        }

        let widgetData = FlowHistoryWidgetData(
            historyID: historyID,
            experienceID: experienceID,
            experienceTitle: experienceTitle,
            experienceEmoji: experienceEmoji,
            outputMessage: outputMessage,
            timeRun: timeRun
        )

        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(widgetData)
            sharedDefaults.set(data, forKey: flowHistoryKey)
            sharedDefaults.synchronize()
        } catch {
            print("⚠️ WidgetDataService: Failed to encode flow history: \(error)")
        }
    }

    /// Get the latest flow history from shared storage (called by widget extension)
    func getLatestFlowHistory() -> FlowHistoryWidgetData? {
        guard let sharedDefaults = sharedUserDefaults else {
            return nil
        }

        guard let data = sharedDefaults.data(forKey: flowHistoryKey) else {
            return nil
        }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(FlowHistoryWidgetData.self, from: data)
        } catch {
            print("⚠️ WidgetDataService: Failed to decode flow history: \(error)")
            return nil
        }
    }
}

/// Data structure for widget display
struct FlowHistoryWidgetData: Codable {
    let historyID: UUID
    let experienceID: UUID
    let experienceTitle: String
    let experienceEmoji: String
    let outputMessage: String
    let timeRun: Date
}

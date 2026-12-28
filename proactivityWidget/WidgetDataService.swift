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
    // Widget type dispatch — nil treated as "text" for backward compatibility
    let widgetType: String?        // "text" | "map" | "photo"
    // Map widget fields
    let mapLatitude: Double?
    let mapLongitude: Double?
    let mapPlaceName: String?
    // Photo widget fields
    let imageCacheFilename: String?  // Filename within App Group container
    let imageTitle: String?          // name of place/app for widget
    let shortCaption: String?        // max 6 words for widget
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
        timeRun: Date,
        widgetType: String? = nil,
        mapLatitude: Double? = nil,
        mapLongitude: Double? = nil,
        mapPlaceName: String? = nil,
        imageCacheFilename: String? = nil,
        imageTitle: String? = nil,
        shortCaption: String? = nil
    ) {
        guard let sharedDefaults = sharedUserDefaults else { return }

        let widgetData = FlowHistoryWidgetData(
            historyID: historyID,
            experienceID: experienceID,
            experienceTitle: experienceTitle,
            experienceEmoji: experienceEmoji,
            outputEmoji: outputEmoji,
            outputMessage: outputMessage,
            timeRun: timeRun,
            widgetType: widgetType,
            mapLatitude: mapLatitude,
            mapLongitude: mapLongitude,
            mapPlaceName: mapPlaceName,
            imageCacheFilename: imageCacheFilename,
            imageTitle: imageTitle,
            shortCaption: shortCaption
        )

        encodeAndStore(widgetData, forKey: flowHistoryKey, in: sharedDefaults)
    }

    /// Get the latest flow history from shared storage (called by widget extension)
    func getLatestFlowHistory() -> FlowHistoryWidgetData? {
        guard let sharedDefaults = sharedUserDefaults else { return nil }
        return decode(FlowHistoryWidgetData.self, forKey: flowHistoryKey, from: sharedDefaults)
    }

    // MARK: - Per-Experience Data

    // MARK: - Image Cache (App Group container)

    /// Save downloaded image data to the shared App Group container
    @discardableResult
    func saveImageToAppGroup(data: Data, filename: String) -> Bool {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else { return false }
        let fileURL = containerURL.appendingPathComponent(filename)
        return (try? data.write(to: fileURL)) != nil
    }

    /// Get the URL for a cached image in the App Group container
    func imageURLInAppGroup(filename: String) -> URL? {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else { return nil }
        return containerURL.appendingPathComponent(filename)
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

    /// Remove everything shared with the widget, including cached images
    func clearAll() {
        sharedUserDefaults?.removePersistentDomain(forName: appGroupIdentifier)
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ), let files = try? FileManager.default.contentsOfDirectory(
            at: containerURL, includingPropertiesForKeys: nil
        ) else { return }
        for file in files where file.pathExtension == "jpg" {
            try? FileManager.default.removeItem(at: file)
        }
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

//
//  FlowHistoryService.swift
//  proactivity
//
//  Created by Gary Smith on 11/1/25.
//

import Foundation
import SwiftData
import WidgetKit

@Observable
class FlowHistoryService {
    private let modelContext: ModelContext
    
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }
    
    // MARK: - Widget Sync
    
    /// Sync the most recent existing flow history entry to widget storage
    /// Call this on app launch to ensure widget has data if history already exists
    func syncLatestExistingHistoryToWidget() {
        let allHistory = getAllHistory()
        guard !allHistory.isEmpty else {
            return
        }

        // Keep global fallback in sync with the newest entry.
        if let latestHistory = allHistory.first {
            syncLatestToWidget(latestHistory)
        }

        // Backfill per-experience widget data so selecting an older experience
        // doesn't incorrectly fall back to whatever was most recently run.
        var latestByExperience: [UUID: FlowHistory] = [:]
        for history in allHistory {
            if latestByExperience[history.experienceID] == nil {
                latestByExperience[history.experienceID] = history
            }
        }

        for history in latestByExperience.values {
            syncForSelectedExperience(history)
        }
    }
    
    /// Sync the most recent flow history entry to widget storage
    private func syncLatestToWidget(_ history: FlowHistory) {
        let experienceID = history.experienceID
        let experienceDescriptor = FetchDescriptor<Experience>(
            predicate: #Predicate { $0.experience_ID == experienceID }
        )
        guard let experience = try? modelContext.fetch(experienceDescriptor).first else {
            print("⚠️ Experience not found for widget sync")
            return
        }

        let fields = extractWidgetFields(from: history)
        let widgetData = FlowHistoryWidgetData(
            historyID: history.historyID,
            experienceID: history.experienceID,
            experienceTitle: experience.title,
            experienceEmoji: experience.img,
            outputEmoji: fields.outputEmoji,
            outputMessage: fields.message,
            timeRun: history.timeRun,
            widgetType: fields.widgetType,
            mapLatitude: fields.mapLatitude,
            mapLongitude: fields.mapLongitude,
            mapPlaceName: fields.mapPlaceName,
            imageCacheFilename: fields.imageCacheFilename
        )

        WidgetDataService.shared.syncLatestFlowHistory(
            historyID: widgetData.historyID,
            experienceID: widgetData.experienceID,
            experienceTitle: widgetData.experienceTitle,
            experienceEmoji: widgetData.experienceEmoji,
            outputEmoji: widgetData.outputEmoji,
            outputMessage: widgetData.outputMessage,
            timeRun: widgetData.timeRun,
            widgetType: widgetData.widgetType,
            mapLatitude: widgetData.mapLatitude,
            mapLongitude: widgetData.mapLongitude,
            mapPlaceName: widgetData.mapPlaceName,
            imageCacheFilename: widgetData.imageCacheFilename
        )
        WidgetDataService.shared.syncFlowHistoryForExperience(widgetData)
        WidgetCenter.shared.reloadTimelines(ofKind: "proactivityWidget")
    }

    /// Sync a single history entry only to its per-experience widget slot.
    private func syncForSelectedExperience(_ history: FlowHistory) {
        let experienceID = history.experienceID
        let experienceDescriptor = FetchDescriptor<Experience>(
            predicate: #Predicate { $0.experience_ID == experienceID }
        )
        guard let experience = try? modelContext.fetch(experienceDescriptor).first else { return }

        let fields = extractWidgetFields(from: history)
        let widgetData = FlowHistoryWidgetData(
            historyID: history.historyID,
            experienceID: history.experienceID,
            experienceTitle: experience.title,
            experienceEmoji: experience.img,
            outputEmoji: fields.outputEmoji,
            outputMessage: fields.message,
            timeRun: history.timeRun,
            widgetType: fields.widgetType,
            mapLatitude: fields.mapLatitude,
            mapLongitude: fields.mapLongitude,
            mapPlaceName: fields.mapPlaceName,
            imageCacheFilename: fields.imageCacheFilename
        )
        WidgetDataService.shared.syncFlowHistoryForExperience(widgetData)
    }

    // MARK: - Widget Field Extraction

    private struct WidgetFields {
        var message: String
        var outputEmoji: String?
        var widgetType: String
        var mapLatitude: Double?
        var mapLongitude: Double?
        var mapPlaceName: String?
        var imageCacheFilename: String?
    }

    /// Detects the output type in `history.outputData` and extracts widget-relevant fields.
    private func extractWidgetFields(from history: FlowHistory) -> WidgetFields {
        // Try MapOutput first
        if let mapOut = try? history.getOutputAsJSON(MapOutput.self), mapOut.latitude != 0 {
            return WidgetFields(
                message: mapOut.tagline ?? mapOut.message,
                outputEmoji: mapOut.emoji,
                widgetType: "map",
                mapLatitude: mapOut.latitude,
                mapLongitude: mapOut.longitude,
                mapPlaceName: mapOut.placeName,
                imageCacheFilename: mapOut.mapSnapshotFilename
            )
        }
        // Try PhotoOutput
        if let photoOut = try? history.getOutputAsJSON(PhotoOutput.self), photoOut.style == "photo" {
            return WidgetFields(
                message: photoOut.message,
                outputEmoji: photoOut.emoji,
                widgetType: "photo",
                imageCacheFilename: photoOut.imageCacheFilename
            )
        }
        // Fall back to BasicOutput
        var message: String
        var outputEmoji: String?
        if let outputString = history.getOutputAsString() {
            if let basicOutput = try? history.getOutputAsJSON(BasicOutput.self) {
                if let nested = decodeBasicOutput(from: basicOutput.message) {
                    message = nested.message
                    outputEmoji = nested.emoji ?? basicOutput.emoji
                } else {
                    message = basicOutput.message
                    outputEmoji = basicOutput.emoji
                }
            } else {
                message = outputString
            }
        } else {
            message = "No output available"
        }
        return WidgetFields(message: message, outputEmoji: outputEmoji, widgetType: "text")
    }

    // MARK: - Image Download & Caching

    /// Downloads an image from `urlString` and saves it to the App Group container.
    /// Returns the cached filename on success, or nil on failure.
    func downloadAndCacheImage(from urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              data.count > 1024 else { return nil }  // Ignore tiny/invalid responses
        let filename = "\(UUID().uuidString).jpg"
        return WidgetDataService.shared.saveImageToAppGroup(data: data, filename: filename) ? filename : nil
    }
    
    /// Decode a BasicOutput from a string, stripping code fences if present.
    private func decodeBasicOutput(from string: String) -> BasicOutput? {
        if let data = string.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(BasicOutput.self, from: data) {
            return parsed
        }
        var stripped = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.hasPrefix("```") {
            stripped = stripped
                .replacingOccurrences(of: "^```json?\\n?", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\n?```$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = stripped.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(BasicOutput.self, from: data) {
                return parsed
            }
        }
        return nil
    }

    private func cleanMarkdown(_ text: String) -> String {
        var cleaned = text
        // Remove markdown headers (##, ###, etc.)
        cleaned = cleaned.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
        // Remove bold markers (**text**)
        cleaned = cleaned.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
        // Remove italic markers (*text*)
        cleaned = cleaned.replacingOccurrences(of: #"(?<!\*)\*([^*]+)\*(?!\*)"#, with: "$1", options: .regularExpression)
        // Clean up extra whitespace
        cleaned = cleaned.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    // MARK: - Create
    
    func createHistoryEntry(
        experienceID: UUID,
        userID: UUID,
        title: String,
        outputData: Data,
        timeRun: Date = .now
    ) -> FlowHistory {
        let history = FlowHistory(
            experienceID: experienceID,
            userID: userID,
            title: title,
            outputData: outputData,
            timeRun: timeRun
        )
        
        modelContext.insert(history)
        
        do {
            try modelContext.save()
            // Sync to widget after successful save
            syncLatestToWidget(history)
        } catch {
            print("Failed to save flow history: \(error)")
        }
        
        return history
    }
    
    func createHistoryEntry(
        experienceID: UUID,
        userID: UUID,
        title: String,
        outputString: String,
        timeRun: Date = .now
    ) -> FlowHistory? {
        guard let data = outputString.data(using: .utf8) else {
            print("Failed to convert string to data")
            return nil
        }
        
        return createHistoryEntry(
            experienceID: experienceID,
            userID: userID,
            title: title,
            outputData: data,
            timeRun: timeRun
        )
    }
    
    func createHistoryEntry<T: Codable>(
        experienceID: UUID,
        userID: UUID,
        title: String,
        outputObject: T,
        timeRun: Date = .now
    ) -> FlowHistory? {
        do {
            let data = try JSONEncoder().encode(outputObject)
            return createHistoryEntry(
                experienceID: experienceID,
                userID: userID,
                title: title,
                outputData: data,
                timeRun: timeRun
            )
        } catch {
            print("Failed to encode output object: \(error)")
            return nil
        }
    }
    
    // MARK: - Read
    
    func getAllHistory() -> [FlowHistory] {
        let descriptor = FetchDescriptor<FlowHistory>(
            sortBy: [SortDescriptor(\.timeRun, order: .reverse)]
        )
        
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            print("Failed to fetch history: \(error)")
            return []
        }
    }
    
    func getHistoryForUser(_ userID: UUID) -> [FlowHistory] {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.userID == userID },
            sortBy: [SortDescriptor(\.timeRun, order: .reverse)]
        )
        
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            print("Failed to fetch user history: \(error)")
            return []
        }
    }
    
    func getHistoryForExperience(_ experienceID: UUID) -> [FlowHistory] {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.experienceID == experienceID },
            sortBy: [SortDescriptor(\.timeRun, order: .reverse)]
        )
        
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            print("Failed to fetch experience history: \(error)")
            return []
        }
    }
    
    func getHistoryForUserAndExperience(userID: UUID, experienceID: UUID) -> [FlowHistory] {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.userID == userID && $0.experienceID == experienceID },
            sortBy: [SortDescriptor(\.timeRun, order: .reverse)]
        )
        
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            print("Failed to fetch user-experience history: \(error)")
            return []
        }
    }
    
    func getHistoryEntry(by historyID: UUID) -> FlowHistory? {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.historyID == historyID }
        )
        
        do {
            return try modelContext.fetch(descriptor).first
        } catch {
            print("Failed to fetch history entry: \(error)")
            return nil
        }
    }
    
    // MARK: - Update
    
    func updateHistoryTitle(_ historyID: UUID, newTitle: String) {
        guard let history = getHistoryEntry(by: historyID) else {
            print("History entry not found")
            return
        }
        
        history.title = newTitle
        history.updatedAt = .now
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to update history title: \(error)")
        }
    }
    
    func updateHistoryOutput(_ historyID: UUID, newOutputData: Data) {
        guard let history = getHistoryEntry(by: historyID) else {
            print("History entry not found")
            return
        }
        
        history.outputData = newOutputData
        history.updatedAt = .now
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to update history output: \(error)")
        }
    }
    
    func updateHistoryTimeRun(_ historyID: UUID, newTime: Date) {
        guard let history = getHistoryEntry(by: historyID) else {
            print("History entry not found")
            return
        }
        
        history.updateTimeRun(to: newTime)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to update history time: \(error)")
        }
    }
    
    // MARK: - Delete
    
    func deleteHistoryEntry(_ historyID: UUID) {
        guard let history = getHistoryEntry(by: historyID) else {
            print("History entry not found")
            return
        }
        
        modelContext.delete(history)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to delete history entry: \(error)")
        }
    }
    
    func deleteHistoryEntry(_ history: FlowHistory) {
        modelContext.delete(history)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to delete history entry: \(error)")
        }
    }
    
    func deleteAllHistoryForUser(_ userID: UUID) {
        let historyEntries = getHistoryForUser(userID)
        
        for history in historyEntries {
            modelContext.delete(history)
        }
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to delete user history: \(error)")
        }
    }
    
    func deleteAllHistoryForExperience(_ experienceID: UUID) {
        let historyEntries = getHistoryForExperience(experienceID)
        
        for history in historyEntries {
            modelContext.delete(history)
        }
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to delete experience history: \(error)")
        }
    }
    
    // MARK: - Statistics
    
    func getHistoryCount(forUser userID: UUID) -> Int {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.userID == userID }
        )
        
        do {
            return try modelContext.fetchCount(descriptor)
        } catch {
            print("Failed to fetch history count: \(error)")
            return 0
        }
    }
    
    func getHistoryCount(forExperience experienceID: UUID) -> Int {
        let descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.experienceID == experienceID }
        )
        
        do {
            return try modelContext.fetchCount(descriptor)
        } catch {
            print("Failed to fetch experience history count: \(error)")
            return 0
        }
    }
    
    func getLastRunTime(forUserAndExperience userID: UUID, experienceID: UUID) -> Date? {
        var descriptor = FetchDescriptor<FlowHistory>(
            predicate: #Predicate { $0.userID == userID && $0.experienceID == experienceID },
            sortBy: [SortDescriptor(\.timeRun, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        
        do {
            return try modelContext.fetch(descriptor).first?.timeRun
        } catch {
            print("Failed to fetch last run time: \(error)")
            return nil
        }
    }
}

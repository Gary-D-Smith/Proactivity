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
        print("📊 Widget sync: Found \(allHistory.count) flow history entries")
        guard let latestHistory = allHistory.first else {
            print("📊 Widget sync: No flow history exists, nothing to sync")
            return
        }
        print("📊 Widget sync: Syncing latest entry (ID: \(latestHistory.historyID))")
        syncLatestToWidget(latestHistory)
    }
    
    /// Sync the most recent flow history entry to widget storage
    private func syncLatestToWidget(_ history: FlowHistory) {
        // Get the experience to get emoji and title
        let experienceID = history.experienceID
        let experienceDescriptor = FetchDescriptor<Experience>(
            predicate: #Predicate { $0.experience_ID == experienceID }
        )
        
        guard let experience = try? modelContext.fetch(experienceDescriptor).first else {
            print("⚠️ Experience not found for widget sync")
            return
        }
        
        // Extract message from output data (handle BasicOutput format)
        var message: String
        if let outputString = history.getOutputAsString() {
            if let basicOutput = try? history.getOutputAsJSON(BasicOutput.self) {
                message = basicOutput.message
            } else {
                message = outputString
            }
        } else {
            message = "No output available"
        }
        
        // Clean markdown (same as FlowHistoryDisplay)
        message = cleanMarkdown(message)
        
        // Sync to widget
        print("📊 Widget sync: Syncing to widget - Experience: \(experience.title), Message length: \(message.count)")
        WidgetDataService.shared.syncLatestFlowHistory(
            historyID: history.historyID,
            experienceID: history.experienceID,
            experienceTitle: experience.title,
            experienceEmoji: experience.img,
            outputMessage: message,
            timeRun: history.timeRun
        )
        print("✅ Widget sync: Successfully synced to widget")
        
        // Reload widget timeline to show updated data
        WidgetCenter.shared.reloadTimelines(ofKind: "proactivityWidget")
        print("✅ Widget sync: Requested widget timeline reload")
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
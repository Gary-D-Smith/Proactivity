//
//  FlowHistoryModel.swift
//  proactivity
//
//  Created by Gary Smith on 11/1/25.
//

import Foundation
import SwiftData

@Model
final class FlowHistory {
    // Primary key
    @Attribute(.unique) var historyID: UUID
    
    // Foreign keys (matching your existing models)
    var experienceID: UUID  // References Experience.experience_ID
    var userID: UUID        // References User.userID
    
    // Content fields
    var title: String
    var outputData: Data    // Output formatted as data
    var timeRun: Date
    
    // Bookkeeping
    var createdAt: Date
    var updatedAt: Date
    
    init(
        historyID: UUID = UUID(),
        experienceID: UUID,
        userID: UUID,
        title: String,
        outputData: Data,
        timeRun: Date = .now,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.historyID = historyID
        self.experienceID = experienceID
        self.userID = userID
        self.title = title
        self.outputData = outputData
        self.timeRun = timeRun
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    // Convenience methods for working with output data
    func getOutputAsString() -> String? {
        return String(data: outputData, encoding: .utf8)
    }
    
    func getOutputAsJSON<T: Codable>(_ type: T.Type) throws -> T {
        return try JSONDecoder().decode(type, from: outputData)
    }
    
    func setOutputFromString(_ string: String) {
        if let data = string.data(using: .utf8) {
            self.outputData = data
            self.updatedAt = .now
        }
    }
    
    func setOutputFromJSON<T: Codable>(_ object: T) throws {
        self.outputData = try JSONEncoder().encode(object)
        self.updatedAt = .now
    }
    
    // Update the timestamp
    func updateTimeRun(to newTime: Date = .now) {
        self.timeRun = newTime
        self.updatedAt = .now
    }
}
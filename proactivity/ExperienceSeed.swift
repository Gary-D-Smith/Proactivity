//
//  ExperienceSeed.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftData
import Foundation

struct TriggerSpec: Codable { let type: String; let time: String }
struct FlowSpec: Codable { let prompt: String }
struct OutputSpec: Codable { let theme: String; let widget: String? }
struct ExampleSpec: Codable { let title: String; let body: String; let image: String? }

extension Data {
    static func from<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try! encoder.encode(value)
    }
}

// TODO: This approach needs fixing - we're creating Experiences without proper user association

@MainActor
func seedDefaultExperiences(context: ModelContext) {
    // WARNING: This creates orphaned experiences with no real user association
    // Prevent duplicates
    do {
        let existingCount = try context.fetchCount(FetchDescriptor<Experience>())
        guard existingCount == 0 else {
            return 
        }
    } catch {
        return
    }

let experiences: [Experience] = [
        Experience(
            title: "Gossip Girl",
            descrip: "Your insider digest of trending stories and whispers around town.",
            img: "💅",
            triggerJSON: Data.from(TriggerSpec(type: "time", time: "08:00Z")),
            flowJSON: Data.from(FlowSpec(prompt: "Summarize trending stories and notable social updates.")),
            creator_ID: UUID(),
            outputSpecsJSON: Data.from(OutputSpec(theme: "light", widget: "card")),
            exampleJSON: Data.from(ExampleSpec(title: "Gossip Girl Digest", body: "Top cultural and campus buzz.", image: nil))
        ),
        Experience(
            title: "Happening In Town",
            descrip: "Every Monday, get a digest of all the live music events happening around you.",
            img: "🏙️",
            triggerJSON: Data.from(TriggerSpec(type: "time", time: "MondayT09:00Z")),
            flowJSON: Data.from(FlowSpec(prompt: "List all live music events happening locally this week.")),
            creator_ID: UUID(),
            outputSpecsJSON: Data.from(OutputSpec(theme: "vibrant", widget: "list")),
            exampleJSON: Data.from(ExampleSpec(title: "Weekly Music Roundup", body: "Concerts, open mics, and festivals near you.", image: nil))
        ),
        Experience(
            title: "Sound Scene",
            descrip: "Every Monday, get a digest of all the live music events happening around you.",
            img: "🎸",
            triggerJSON: Data.from(TriggerSpec(type: "time", time: "MondayT10:00Z")),
            flowJSON: Data.from(FlowSpec(prompt: "Summarize key live performances and new local releases this week.")),
            creator_ID: UUID(),
            outputSpecsJSON: Data.from(OutputSpec(theme: "dark", widget: "carousel")),
            exampleJSON: Data.from(ExampleSpec(title: "Sound Scene", body: "Live shows + new tracks to check out.", image: nil))
        ),
    ]

    for exp in experiences { 
        context.insert(exp)
        print("🐛 Inserted: \(exp.title)")
    }
    
    do {
        try context.save()
    } catch {
        // Handle save error silently or throw if needed
    }
}

@MainActor
func seedDefaultItems(context: ModelContext) {
    // Prevent duplicates
    do {
        let existingCount = try context.fetchCount(FetchDescriptor<Item>())
        guard existingCount == 0 else {
            return 
        }
    } catch {
        return
    }
    
    // Get existing experiences to reference
    do {
        let experiences = try context.fetch(FetchDescriptor<Experience>())
        guard !experiences.isEmpty else {
            print("No experiences found to create items")
            return
        }
        
        // Create some sample items for recent activity using actual experience IDs
        let sampleItems: [Item] = [
            Item(
                timestamp: Calendar.current.date(byAdding: .hour, value: -2, to: .now) ?? .now,
                title: "Daily Gossip Digest",
                experienceID: experiences.first { $0.title == "Gossip Girl" }?.experience_ID
            ),
            Item(
                timestamp: Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now,
                title: "This Week's Live Music",
                experienceID: experiences.first { $0.title == "Happening In Town" }?.experience_ID
            ),
            Item(
                timestamp: Calendar.current.date(byAdding: .hour, value: -6, to: .now) ?? .now,
                title: "Sound Scene Weekly",
                experienceID: experiences.first { $0.title == "Sound Scene" }?.experience_ID
            ),
            Item(
                timestamp: Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now,
                title: "Morning Social Update",
                experienceID: experiences.first { $0.title == "Gossip Girl" }?.experience_ID
            ),
            Item(
                timestamp: Calendar.current.date(byAdding: .hour, value: -12, to: .now) ?? .now,
                title: "Weekend Music Roundup",
                experienceID: experiences.first { $0.title == "Happening In Town" }?.experience_ID
            )
        ]
        
        for item in sampleItems {
            context.insert(item)
            print("🐛 Inserted Item: \(item.title)")
        }
        
        try context.save()
    } catch {
        print("Failed to seed Items: \(error)")
    }
}

// Convenience wrapper: safe to call anywhere; will no-op if already seeded.
@MainActor
public func seedDefaultsIfEmpty(_ context: ModelContext) {
    seedDefaultExperiences(context: context)
    seedDefaultItems(context: context)
}

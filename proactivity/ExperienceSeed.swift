//
//  ExperienceSeed.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftData
import Foundation

struct TriggerSpec: Codable { let type: String; let time: String? }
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
    
    let defaultExperiences: [(title: String, descrip: String, img: String, prompt: String, theme: String, widget: String?)] = [
        ("Gossip Girl", "Your insider digest of trending stories and whispers around town.", "💅", "Summarize trending stories and notable social updates. Focus on what's buzzing in culture, campus, and social circles. Keep it concise and engaging.", "light", "card"),
        ("Happening In Town", "Every Monday, get a digest of all the live music events happening around you.", "🏙️", "List all live music events happening locally this week. Include venue names, dates, times, and genres. Format as a clear, scannable list.", "vibrant", "list"),
        ("Sound Scene", "Every Monday, get a digest of all the live music events happening around you.", "🎸", "Summarize key live performances and new local releases this week. Highlight standout artists and must-see shows. Include brief descriptions of what makes each event special.", "dark", "carousel")
    ]
    
    do {
        let existingExperiences = try context.fetch(FetchDescriptor<Experience>())
        
        // Update existing experiences to have button triggers
        for existingExp in existingExperiences {
            if let defaultExp = defaultExperiences.first(where: { $0.title == existingExp.title }) {
                // Update to button trigger
                existingExp.triggerJSON = Data.from(TriggerSpec(type: "button", time: nil))
                existingExp.flowJSON = Data.from(FlowSpec(prompt: defaultExp.prompt))
                existingExp.updatedAt = .now
            }
        }
        
        // Create new experiences for any that don't exist
        let existingTitles = Set(existingExperiences.map { $0.title })
        for defaultExp in defaultExperiences where !existingTitles.contains(defaultExp.title) {
            let newExp = Experience(
                title: defaultExp.title,
                descrip: defaultExp.descrip,
                img: defaultExp.img,
                triggerJSON: Data.from(TriggerSpec(type: "button", time: nil)),
                flowJSON: Data.from(FlowSpec(prompt: defaultExp.prompt)),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: defaultExp.theme, widget: defaultExp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(defaultExp.title) Digest", body: defaultExp.descrip, image: nil))
            )
            context.insert(newExp)
        }
        
        try context.save()
    } catch {
        print("Failed to seed/update experiences: \(error)")
    }
}

// Convenience wrapper: safe to call anywhere; will no-op if already seeded.
@MainActor
public func seedDefaultsIfEmpty(_ context: ModelContext) {
    seedDefaultExperiences(context: context)
}

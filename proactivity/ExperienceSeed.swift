//
//  ExperienceSeed.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftData
import Foundation

struct TriggerSpec: Codable {
    let type: String           // "button", "interval", "time", "weather"
    let time: String?          // For "time" type (cron expression)
    let intervalMinutes: Int?  // For "interval" type

    init(type: String, time: String? = nil, intervalMinutes: Int? = nil) {
        self.type = type
        self.time = time
        self.intervalMinutes = intervalMinutes
    }
}
struct FlowSpec: Codable {
    let prompt: String
    let contextDependencies: [String]?
    let needsWebSearch: Bool?

    init(prompt: String, contextDependencies: [String]? = nil, needsWebSearch: Bool? = nil) {
        self.prompt = prompt
        self.contextDependencies = contextDependencies
        self.needsWebSearch = needsWebSearch
    }
}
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
    
    // Button-triggered experiences
    let buttonExperiences: [(title: String, descrip: String, img: String, prompt: String, theme: String, widget: String?)] = [
        ("Gossip Girl", "Your insider digest of trending stories and whispers around town.", "💅", "Summarize trending stories and notable social updates. Focus on what's buzzing in culture, campus, and social circles. Keep it concise and engaging.", "light", "card"),
        ("Happening In Town", "Every Monday, get a digest of all the live music events happening around you.", "🏙️", "List all live music events happening locally this week. Include venue names, dates, times, and genres. Format as a clear, scannable list.", "vibrant", "list"),
        ("Sound Scene", "Every Monday, get a digest of all the live music events happening around you.", "🎸", "Summarize key live performances and new local releases this week. Highlight standout artists and must-see shows. Include brief descriptions of what makes each event special.", "dark", "carousel")
    ]

    // Interval-triggered experiences (runs automatically on Firebase schedule)
    let intervalExperiences: [(title: String, descrip: String, img: String, prompt: String, theme: String, widget: String?, intervalMinutes: Int, contextDependencies: [String]?)] = [
        ("Quick Update", "A motivational thought delivered every minute (for testing).", "⚡", "Give me a one-sentence motivational thought for right now. Be creative and inspiring.", "vibrant", nil, 1, nil),
        ("Local Gem", "Discover a hidden gem near you, recommended based on your current location.", "💎", "Based on the user's current location coordinates, recommend one specific interesting local place they should visit. This could be a cafe, park, bookshop, viewpoint, gallery, or any unique spot. Include the place name, what makes it special, a brief description of the vibe, and roughly how far it might be from the user. Keep it to 3-4 sentences. Be specific and creative — avoid generic chain restaurants.", "vibrant", "card", 30, ["location", "time"]),
        ("Weather Poem", "A short poem inspired by the weather outside right now.", "🌦️", "Write a short, evocative poem (4-8 lines) inspired by the current weather conditions at the user's location. Weave in the temperature, the time of day, and the atmospheric mood. Make it feel personal and present-tense, as if the reader is standing outside right now experiencing this weather. Do not title the poem.", "dark", nil, 30, ["weather", "time"])
    ]
    
    do {
        let existingExperiences = try context.fetch(FetchDescriptor<Experience>())
        let existingTitles = Set(existingExperiences.map { $0.title })

        // Update existing button experiences
        for existingExp in existingExperiences {
            if let defaultExp = buttonExperiences.first(where: { $0.title == existingExp.title }) {
                existingExp.triggerJSON = Data.from(TriggerSpec(type: "button"))
                existingExp.flowJSON = Data.from(FlowSpec(prompt: defaultExp.prompt, needsWebSearch: true))
                existingExp.updatedAt = .now
            }
        }

        // Create new button experiences
        for defaultExp in buttonExperiences where !existingTitles.contains(defaultExp.title) {
            let newExp = Experience(
                title: defaultExp.title,
                descrip: defaultExp.descrip,
                img: defaultExp.img,
                triggerJSON: Data.from(TriggerSpec(type: "button")),
                flowJSON: Data.from(FlowSpec(prompt: defaultExp.prompt, needsWebSearch: true)),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: defaultExp.theme, widget: defaultExp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(defaultExp.title) Digest", body: defaultExp.descrip, image: nil))
            )
            context.insert(newExp)
        }

        // Create interval-triggered experiences
        for intervalExp in intervalExperiences where !existingTitles.contains(intervalExp.title) {
            let newExp = Experience(
                title: intervalExp.title,
                descrip: intervalExp.descrip,
                img: intervalExp.img,
                triggerJSON: Data.from(TriggerSpec(type: "interval", intervalMinutes: intervalExp.intervalMinutes)),
                flowJSON: Data.from(FlowSpec(prompt: intervalExp.prompt, contextDependencies: intervalExp.contextDependencies)),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: intervalExp.theme, widget: intervalExp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(intervalExp.title) Result", body: intervalExp.descrip, image: nil))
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

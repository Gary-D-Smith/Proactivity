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
    let outputLength: String? // "short", "medium", "long"

    init(prompt: String, contextDependencies: [String]? = nil, needsWebSearch: Bool? = nil, outputLength: String? = nil) {
        self.prompt = prompt
        self.contextDependencies = contextDependencies
        self.needsWebSearch = needsWebSearch
        self.outputLength = outputLength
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
    let buttonExperiences: [(title: String, descrip: String, img: String, prompt: String, theme: String, widget: String?, outputLength: String)] = [
        ("Gossip Girl", "Your insider digest of trending stories and whispers around town.", "💅", "Summarize trending stories and notable social updates. Focus on what's buzzing in culture, campus, and social circles. Keep it concise and engaging.", "light", "card", "medium"),
        ("Happening In Town", "Every Monday, get a digest of all the live music events happening around you.", "🏙️", "List all live music events happening locally this week. Include venue names, dates, times, and genres. Format as a clear, scannable list.", "vibrant", "list", "medium"),
        ("Sound Scene", "Every Monday, get a digest of all the live music events happening around you.", "🎸", "Summarize key live performances and new local releases this week. Highlight standout artists and must-see shows. Include brief descriptions of what makes each event special.", "dark", "carousel", "medium")
    ]

    // Interval-triggered experiences (runs automatically on Firebase schedule)
    let intervalExperiences: [(title: String, descrip: String, img: String, prompt: String, theme: String, widget: String?, intervalMinutes: Int, contextDependencies: [String]?, outputLength: String)] = [
        ("Quick Update", "A motivational thought delivered every minute (for testing).", "💬", "Give me a one-sentence motivational thought for right now. Be creative and inspiring.", "vibrant", "card", 1, nil, "short"),
        ("Local Gem", "Discover a hidden gem near you, recommended based on your current location.", "💎", "Based on the user's current location coordinates, recommend one specific interesting local place they should visit. This could be a cafe, park, bookshop, viewpoint, gallery, or any unique spot. Include the place name, what makes it special, a brief description of the vibe, and roughly how far it might be from the user. Keep it to 3-4 sentences. Be specific and creative — avoid generic chain restaurants. Also return 'imageTitle' (the name of the place, max 3 words) and 'shortCaption' (a punchy reason to visit, max 6 words) in the JSON response.", "vibrant", "map", 30, ["location", "time"], "medium"),
        ("Weather Poem", "A short poem inspired by the weather outside right now.", "🌦️", "Write a short, evocative poem (4-8 lines) inspired by the current weather conditions at the user's location. Weave in the temperature, the time of day, and the atmospheric mood. Make it feel personal and present-tense, as if the reader is standing outside right now experiencing this weather. Do not title the poem.", "dark", "card", 30, ["weather", "time"], "medium")
    ]
    
    // All new proactive experiences (interval-triggered, category-tagged)
    typealias ProactiveExp = (
        title: String, descrip: String, img: String,
        prompt: String, theme: String, widget: String?,
        intervalMinutes: Int, contextDependencies: [String]?,
        needsWebSearch: Bool, category: String, outputLength: String
    )
    let proactiveExperiences: [ProactiveExp] = [

        // MARK: Touch Grass
        (
            title: "Nearby Monument",
            descrip: "The nearest public monument or landmark worth visiting right now.",
            img: "🗿",
            prompt: "Based on the user's current location coordinates, identify a single, randomly selected public monument, statue, or cultural landmark they should visit. Include the exact location, what makes it significant, a brief history, and the best time to visit. Be specific and local — no generic suggestions. Also return 'imageTitle' (the name of the monument, max 3 words) and 'shortCaption' (a punchy reason to visit, max 6 words) in the JSON response.",
            theme: "vibrant", widget: "map",
            intervalMinutes: 240,
            contextDependencies: ["location", "time"],
            needsWebSearch: true,
            category: "touch_grass",
            outputLength: "short"
        ),
        (
            title: "Friend Check-In",
            descrip: "A nudge to reconnect with someone you haven't spoken to in a while.",
            img: "📱",
            prompt: "Suggest one specific type of person the user has probably drifted from. Give a warm, specific conversation starter they could actually send right now. Make it feel natural, not forced. Include why maintaining this kind of connection matters.",
            theme: "light", widget: "card",
            intervalMinutes: 1440,
            contextDependencies: ["time"],
            needsWebSearch: false,
            category: "touch_grass",
            outputLength: "short"
        ),
        (
            title: "Free Events Nearby",
            descrip: "Free or low-cost events happening near you in the next few days.",
            img: "🎉",
            prompt: "Find free or low-cost events happening near the user's location in the next 3 days. Include event names, dates, times, venues, and what makes each worth attending. Focus on community events, outdoor activities, markets, performances, or exhibits. Format as a concise scannable list.",
            theme: "vibrant", widget: "list",
            intervalMinutes: 720,
            contextDependencies: ["location", "time"],
            needsWebSearch: true,
            category: "touch_grass",
            outputLength: "short"
        ),
        (
            title: "Go Touch Grass",
            descrip: "One concrete suggestion to get off your phone and into the real world.",
            img: "🌱",
            prompt: "Based on the current time of day and weather, give the user one specific, grounding suggestion for how to 'touch grass' — something physical, social, or sensory that pulls them off their screen and into the real world. Be direct and actionable. No vague advice. Make it feel immediately doable.",
            theme: "light", widget: "card",
            intervalMinutes: 120,
            contextDependencies: ["time", "weather"],
            needsWebSearch: false,
            category: "touch_grass",
            outputLength: "short"
        ),

        // MARK: Creative Hustle
        (
            title: "Creative Spark",
            descrip: "A context-aware creative prompt tailored to your surroundings right now.",
            img: "✨",
            prompt: "Based on the current time of day, weather, and the user's location, generate one sharp, specific creative prompt. Make it feel immediate and situational — something the user can act on in the next 10 minutes without any tools. Examples: 'What does this rain sound like? Describe it in 3 words', 'Draw what you see from your window right now'. Vary the medium (writing, drawing, observation, sound).",
            theme: "dark", widget: "card",
            intervalMinutes: 180,
            contextDependencies: ["time", "location", "weather"],
            needsWebSearch: false,
            category: "creative_hustle",
            outputLength: "short"
        ),
        (
            title: "Photo Quest",
            descrip: "A specific photographic mission you can complete right now.",
            img: "📸",
            prompt: "Give the user a specific photographic mission they can complete in the next 15 minutes based on the current time of day and their likely surroundings. Be specific and evocative — frame it like a photographer's assignment. Examples: 'Find something that casts an interesting shadow in this light', 'Capture a color you rarely notice', 'Photograph the most mundane object nearby as if it were precious'. Include a brief note on what makes this kind of shot interesting. Use web search to find a direct image URL that exemplifies the type of shot you're describing — a real photo that shows the aesthetic or subject matter — and include it as 'imageUrl' (must be a direct image link ending in .jpg, .jpeg, .png, or .webp). Also return 'imageTitle' (the shot concept, max 3 words) and 'shortCaption' (a brief evocative description, max 6 words) in the JSON response.",
            theme: "dark", widget: "photo",
            intervalMinutes: 360,
            contextDependencies: ["time", "location"],
            needsWebSearch: false,
            category: "creative_hustle",
            outputLength: "short"
        ),
        (
            title: "Nearest Muse",
            descrip: "The closest museum, gallery, or creative space worth visiting near you.",
            img: "🖼️",
            prompt: "Find the nearest museum, art gallery, creative space, or cultural venue to the user's location. Describe the current exhibition or highlights, opening hours, what makes it worth the visit for creative inspiration, and any upcoming events. Use web search to ensure the information is current. Also return 'imageTitle' (the name of the museum, max 3 words) and 'shortCaption' (a punchy reason to visit, max 6 words) in the JSON response.",
            theme: "vibrant", widget: "map",
            intervalMinutes: 720,
            contextDependencies: ["location"],
            needsWebSearch: true,
            category: "creative_hustle",
            outputLength: "medium"
        ),
        (
            title: "Inspiration Spot",
            descrip: "A visually inspiring nearby spot with a photo to pull you out of your head.",
            img: "💡",
            prompt: "Find a visually striking or creatively inspiring location near the user — a viewpoint, street art wall, interesting architecture, garden, or atmospheric spot. Use web search to find it and include a direct image URL of the spot in the imageUrl field (must be a direct image link ending in .jpg, .jpeg, .png, or .webp). In the message, describe what makes it visually interesting, the best time to go, and one creative exercise to try when you're there. Also return 'imageTitle' (the name of the spot, max 3 words) and 'shortCaption' (a brief relevant insight, max 6 words) in the JSON response.",
            theme: "dark", widget: "photo",
            intervalMinutes: 480,
            contextDependencies: ["location"],
            needsWebSearch: true,
            category: "creative_hustle",
            outputLength: "medium"
        ),

        // MARK: Locked In
        (
            title: "Coffee Shop Hop",
            descrip: "The best nearby coffee shop for focused work, with reviews to back it up.",
            img: "☕",
            prompt: "Find the best-reviewed independent coffee shop near the user's location that would be great for focused work or studying. Include its standout features (wifi quality, seating, noise level, specialty drinks), peak quiet hours if known, and why it's worth the visit. Prioritise places with a reputation for being work-friendly. Also return 'imageTitle' (the name of the coffee shop, max 3 words) and 'shortCaption' (a punchy detail about the vibe, max 6 words) in the JSON response.",
            theme: "light", widget: "map",
            intervalMinutes: 360,
            contextDependencies: ["location"],
            needsWebSearch: true,
            category: "locked_in",
            outputLength: "medium"
        ),
        (
            title: "App Jail",
            descrip: "The app most stealing your time right now — put it away.",
            img: "📵",
            prompt: "Based on the current time of day, identify which single social media or short-video app the user is most likely to be wasting time on right now (e.g. Instagram, TikTok, YouTube Shorts, Twitter/X). Use web search to find the official App Store icon URL for that app from the iTunes Search API (search for it at https://itunes.apple.com/search?term=APPNAME&entity=software&limit=1 and use the artworkUrl100 field as the imageUrl). In the message, name the app, call it out directly, and give one specific alternative thing to do for the next 30 minutes instead. Be direct and a little provocative. Also return 'imageTitle' (the name of the app, max 2 words) and 'shortCaption' (a punchy call-to-action, max 6 words) in the JSON response.",
            theme: "dark", widget: "photo",
            intervalMinutes: 180,
            contextDependencies: ["time"],
            needsWebSearch: true,
            category: "locked_in",
            outputLength: "short"
        ),
        (
            title: "Power Hour",
            descrip: "A proactive boost to get you into a focused, productive state right now.",
            img: "⚡",
            prompt: "Based on the current time of day and weather, craft a short, energising message to help the user transition into a focused, productive state. Include one evidence-based or counterintuitive tip for sustaining cognitive energy in the next 90 minutes — no generic advice like 'drink water' or 'take breaks'. Make it feel personal and immediate. Finish with a one-line mantra for this specific session.",
            theme: "dark", widget: "card",
            intervalMinutes: 120,
            contextDependencies: ["time", "weather"],
            needsWebSearch: false,
            category: "locked_in",
            outputLength: "medium"
        ),

        // MARK: Gym Rat
        (
            title: "Exercise Drop",
            descrip: "One random exercise or movement to try today.",
            img: "🏋️",
            prompt: "Suggest one specific, interesting exercise or movement drill to try today. It could be a strength move, mobility exercise, sport-specific drill, or an unusual bodyweight challenge. Based on the current time of day, suggest whether it's best done now or later. Include: how to perform it correctly (2-3 steps), what it trains, why it's underrated or worth trying, and a beginner modification if needed. Use web search to find a direct image URL demonstrating the exercise (a clean instructional or action photo) and include it as 'imageUrl' (must be a direct image link ending in .jpg, .jpeg, .png, or .webp). Also return 'imageTitle' (the exercise name, max 3 words) and 'shortCaption' (a punchy description of what it targets, max 6 words) in the JSON response.",
            theme: "vibrant", widget: "photo",
            intervalMinutes: 480,
            contextDependencies: ["time"],
            needsWebSearch: true,
            category: "gym_rat",
            outputLength: "medium"
        ),
        (
            title: "Fitness News",
            descrip: "The most interesting fitness study or sports news of the day.",
            img: "📰",
            prompt: "Find the single most interesting fitness, sports science, or training news story published in the last 24-48 hours. Summarise the key finding in 2-3 sentences, explain what it means for everyday training, and include any actionable takeaway. Prioritise novel findings over rehashed advice.",
            theme: "light", widget: "card",
            intervalMinutes: 1440,
            contextDependencies: nil,
            needsWebSearch: true,
            category: "gym_rat",
            outputLength: "medium"
        ),
        (
            title: "Big Dog Energy",
            descrip: "A short, powerful affirmation delivered with zero fluff.",
            img: "🐕",
            prompt: "Deliver a short, powerful affirmation or motivational statement tailored to the current time of day. It should feel like advice from the most confident, no-excuses person you know — direct, specific, zero filler. No clichés. Tailor the energy to the time: early morning = ignition, midday = push-through, evening = finish strong. Maximum 3 sentences.",
            theme: "dark", widget: "card",
            intervalMinutes: 240,
            contextDependencies: ["time"],
            needsWebSearch: false,
            category: "gym_rat",
            outputLength: "short"
        ),

        // MARK: Side Quest
        (
            title: "Hobby Roulette",
            descrip: "A random lesser-known hobby you could actually start today.",
            img: "🎲",
            prompt: "Suggest one unconventional or lesser-known hobby the user could start exploring today. Avoid the obvious (painting, yoga, chess). Think: unusual crafts, niche sports, obscure skills, subculture hobbies. Include: what makes it interesting, what you need to get started (time + cost), one specific thing to do today to dip your toes in, and a link to a beginner resource. Keep it genuinely surprising.",
            theme: "vibrant", widget: "card",
            intervalMinutes: 1440,
            contextDependencies: nil,
            needsWebSearch: true,
            category: "side_quest",
            outputLength: "medium"
        ),
        (
            title: "Today's Quest",
            descrip: "A specific mini-adventure you can do today based on where you are.",
            img: "🧭",
            prompt: "Based on the user's location and the current time, generate a specific, actionable mini-adventure quest they can complete today. It should involve a real destination — food, a landmark, a hidden gem, an activity, or an event. Describe what the quest involves, why it's worth doing, estimated time commitment, and what to look for when you get there. Also return 'imageTitle' (the quest destination name, max 3 words) and 'shortCaption' (a punchy objective, max 6 words) in the JSON response.",
            theme: "vibrant", widget: "map",
            intervalMinutes: 360,
            contextDependencies: ["location", "time"],
            needsWebSearch: true,
            category: "side_quest",
            outputLength: "medium"
        ),
        (
            title: "Local Events",
            descrip: "Free or interesting events happening near you this week.",
            img: "🎫",
            prompt: "Find free or interesting events happening near the user's location this week. Include community gatherings, outdoor activities, markets, performances, film screenings, workshops, or exhibits. Format as a short, scannable list with event name, date, time, location, and one reason to go. Prioritise events that are unusual or off the beaten path.",
            theme: "vibrant", widget: "list",
            intervalMinutes: 720,
            contextDependencies: ["location", "time"],
            needsWebSearch: true,
            category: "side_quest",
            outputLength: "medium"
        ),
        (
            title: "What's Popping",
            descrip: "The TV show, book, or film that fits the vibe of this exact moment.",
            img: "📺",
            prompt: "Based on the current season and cultural moment, recommend one piece of media — a TV show, film, book, or podcast — that's trending or critically praised right now and would fit the vibe perfectly. Include: a brief description (no spoilers), why it fits this specific moment in culture, where to watch or find it, and what kind of mood it's best enjoyed in. Make the recommendation feel personal and opinionated, not like a generic list. Use web search to find a direct image URL for the official poster or cover art and include it as 'imageUrl' (must be a direct image link ending in .jpg, .jpeg, .png, or .webp). Also return 'imageTitle' (the title of the media, max 3 words) and 'shortCaption' (a punchy reason to watch/read, max 6 words) in the JSON response.",
            theme: "light", widget: "photo",
            intervalMinutes: 1440,
            contextDependencies: nil,
            needsWebSearch: true,
            category: "side_quest",
            outputLength: "medium"
        )
    ]

    do {
        let existingExperiences = try context.fetch(FetchDescriptor<Experience>())
        let existingTitles = Set(existingExperiences.map { $0.title })

        // Update existing button experiences
        for existingExp in existingExperiences {
            if let defaultExp = buttonExperiences.first(where: { $0.title == existingExp.title }) {
                existingExp.triggerJSON = Data.from(TriggerSpec(type: "button"))
                existingExp.flowJSON = Data.from(FlowSpec(prompt: defaultExp.prompt, needsWebSearch: true, outputLength: defaultExp.outputLength))
                existingExp.colorHex = "#FFC72C" // Yellow for tools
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
                flowJSON: Data.from(FlowSpec(prompt: defaultExp.prompt, needsWebSearch: true, outputLength: defaultExp.outputLength)),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: defaultExp.theme, widget: defaultExp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(defaultExp.title) Digest", body: defaultExp.descrip, image: nil)),
                colorHex: "#FFC72C"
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
                flowJSON: Data.from(FlowSpec(prompt: intervalExp.prompt, contextDependencies: intervalExp.contextDependencies, outputLength: intervalExp.outputLength)),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: intervalExp.theme, widget: intervalExp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(intervalExp.title) Result", body: intervalExp.descrip, image: nil)),
                colorHex: "#00C875" // Green for updates
            )
            context.insert(newExp)
        }

        func colorForCategory(_ cat: String?) -> String {
            switch cat {
            case "touch_grass": return "#A2D033" // Lime
            case "creative_hustle": return "#9747FF" // Purple
            case "locked_in": return "#4D92EB" // Blue
            case "gym_rat": return "#FF8F1F" // Orange
            case "side_quest": return "#00BFC5" // Cyan
            default: return "#00C875" // Green
            }
        }

        // Update existing proactive experiences (refresh prompts + output specs + colors)
        for existingExp in existingExperiences {
            if let exp = proactiveExperiences.first(where: { $0.title == existingExp.title }) {
                existingExp.flowJSON = Data.from(FlowSpec(
                    prompt: exp.prompt,
                    contextDependencies: exp.contextDependencies,
                    needsWebSearch: exp.needsWebSearch ? true : nil,
                    outputLength: exp.outputLength
                ))
                existingExp.outputSpecsJSON = Data.from(OutputSpec(theme: exp.theme, widget: exp.widget))
                existingExp.colorHex = colorForCategory(exp.category)
                existingExp.updatedAt = .now
            }
        }

        // Create new proactive experiences
        for exp in proactiveExperiences where !existingTitles.contains(exp.title) {
            let newExp = Experience(
                title: exp.title,
                descrip: exp.descrip,
                img: exp.img,
                triggerJSON: Data.from(TriggerSpec(type: "interval", intervalMinutes: exp.intervalMinutes)),
                flowJSON: Data.from(FlowSpec(
                    prompt: exp.prompt,
                    contextDependencies: exp.contextDependencies,
                    needsWebSearch: exp.needsWebSearch ? true : nil,
                    outputLength: exp.outputLength
                )),
                creator_ID: UUID(),
                outputSpecsJSON: Data.from(OutputSpec(theme: exp.theme, widget: exp.widget)),
                exampleJSON: Data.from(ExampleSpec(title: "\(exp.title) Result", body: exp.descrip, image: nil)),
                category: exp.category,
                colorHex: colorForCategory(exp.category)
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

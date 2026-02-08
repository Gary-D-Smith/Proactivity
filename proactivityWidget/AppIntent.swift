//
//  AppIntent.swift
//  proactivityWidget
//
//  Widget configuration intent for selecting which experience to display
//

import WidgetKit
import AppIntents

// MARK: - Experience Entity

struct ExperienceEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Experience")
    static var defaultQuery = ExperienceEntityQuery()

    var id: String
    var title: String
    var emoji: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(emoji) \(title)")
    }
}

// MARK: - Entity Query

struct ExperienceEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ExperienceEntity] {
        let all = WidgetDataService.shared.getAvailableExperiences()
        return all
            .filter { identifiers.contains($0.id.uuidString) }
            .map { ExperienceEntity(id: $0.id.uuidString, title: $0.title, emoji: $0.emoji) }
    }

    func suggestedEntities() async throws -> [ExperienceEntity] {
        WidgetDataService.shared.getAvailableExperiences()
            .map { ExperienceEntity(id: $0.id.uuidString, title: $0.title, emoji: $0.emoji) }
    }

    func defaultResult() async -> ExperienceEntity? {
        nil
    }
}

// MARK: - Configuration Intent

struct SelectExperienceIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Experience"
    static var description: IntentDescription = "Choose which experience to show on this widget."

    @Parameter(title: "Experience")
    var experience: ExperienceEntity?
}

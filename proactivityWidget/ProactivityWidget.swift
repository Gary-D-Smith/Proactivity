//
//  ProactivityWidget.swift
//  proactivityWidget
//
//  Created by Gary Smith on 11/7/25.
//

import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct FlowHistoryTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlowHistoryEntry {
        FlowHistoryEntry(
            date: Date(),
            flowHistory: FlowHistoryWidgetData(
                historyID: UUID(),
                experienceID: UUID(),
                experienceTitle: "Sample Experience",
                experienceEmoji: "✨",
                outputMessage: "This is a sample flow history entry that demonstrates how the widget will look when you have flow history data.",
                timeRun: Date()
            )
        )
    }

    func snapshot(for configuration: SelectExperienceIntent, in context: Context) async -> FlowHistoryEntry {
        getCurrentEntry(for: configuration)
    }

    func timeline(for configuration: SelectExperienceIntent, in context: Context) async -> Timeline<FlowHistoryEntry> {
        let entry = getCurrentEntry(for: configuration)

        // Refresh every 15 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func getCurrentEntry(for configuration: SelectExperienceIntent) -> FlowHistoryEntry {
        let widgetDataService = WidgetDataService.shared

        // If a specific experience is selected, show that experience's data
        if let experienceId = configuration.experience?.id,
           let uuid = UUID(uuidString: experienceId) {
            let selectedData = widgetDataService.getFlowHistoryForExperience(uuid)
            return FlowHistoryEntry(date: Date(), flowHistory: selectedData)
        }

        // Fallback to the global latest
        let flowHistory = widgetDataService.getLatestFlowHistory()
        return FlowHistoryEntry(date: Date(), flowHistory: flowHistory)
    }
}

// MARK: - Entry

struct FlowHistoryEntry: TimelineEntry {
    let date: Date
    let flowHistory: FlowHistoryWidgetData?
}

// MARK: - Widget View

struct FlowHistoryWidgetEntryView: View {
    var entry: FlowHistoryTimelineProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        if let flowHistory = entry.flowHistory {
            FlowHistoryWidgetView(flowHistory: flowHistory, family: family)
        } else {
            EmptyStateView(family: family)
        }
    }
}

// MARK: - Widget Content View

struct FlowHistoryWidgetView: View {
    let flowHistory: FlowHistoryWidgetData
    let family: WidgetFamily

    private var maxLines: Int {
        switch family {
        case .systemSmall:
            return 4
        case .systemMedium:
            return 8
        case .systemLarge:
            return 15
        default:
            return 4
        }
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

    private var cleanedMessage: String {
        cleanMarkdown(flowHistory.outputMessage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Message content
            Text(cleanedMessage)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(maxLines)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            // Experience emoji and title at bottom
            HStack(spacing: 6) {
                Text(flowHistory.experienceEmoji)
                    .font(family == .systemSmall ? .body : .title3)

                Text(flowHistory.experienceTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
    }
}

// MARK: - Empty State View

struct EmptyStateView: View {
    let family: WidgetFamily

    var body: some View {
        VStack(spacing: 8) {
            Text("No flow history yet")
                .font(.headline)
                .foregroundStyle(.secondary)

            Text("Run an experience to see your flow history here")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Widget

struct proactivityWidget: Widget {
    let kind: String = "proactivityWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectExperienceIntent.self, provider: FlowHistoryTimelineProvider()) { entry in
            FlowHistoryWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Experience")
        .description("Shows the latest result from a selected experience.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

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
                outputEmoji: "📝",
                outputMessage: "This is a **sample** entry that shows how the widget looks when you have *flow history* data.",
                timeRun: Date(),
                widgetType: nil,
                mapLatitude: nil,
                mapLongitude: nil,
                mapPlaceName: nil,
                imageCacheFilename: nil,
                imageTitle: nil,
                shortCaption: nil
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
        Group {
            if let flowHistory = entry.flowHistory {
                switch flowHistory.widgetType ?? "text" {
                case "map":
                    MapPinWidgetView(flowHistory: flowHistory, family: family)
                case "photo" where flowHistory.imageCacheFilename != nil:
                    PhotoWidgetView(flowHistory: flowHistory, family: family)
                default:
                    FlowHistoryWidgetView(flowHistory: flowHistory, family: family)
                }
            } else {
                EmptyStateView(family: family)
            }
        }
        .widgetURL(entry.flowHistory.flatMap { URL(string: "proactivity://flow/\($0.historyID)") })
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
                .colorScheme(.light)
                .containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [.white, Color(red: 0.847, green: 0.847, blue: 0.847)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
        .configurationDisplayName("Experience")
        .description("Shows the latest result from a selected experience.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

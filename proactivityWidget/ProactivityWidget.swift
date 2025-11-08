//
//  ProactivityWidget.swift
//  proactivityWidget
//
//  Created by Gary Smith on 11/7/25.
//

import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct FlowHistoryTimelineProvider: TimelineProvider {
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

    func getSnapshot(in context: Context, completion: @escaping (FlowHistoryEntry) -> ()) {
        let entry = getCurrentEntry()
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FlowHistoryEntry>) -> ()) {
        let entry = getCurrentEntry()
        
        // Refresh every 15 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }
    
    private func getCurrentEntry() -> FlowHistoryEntry {
        let widgetDataService = WidgetDataService.shared
        let flowHistory = widgetDataService.getLatestFlowHistory()
        
        return FlowHistoryEntry(
            date: Date(),
            flowHistory: flowHistory
        )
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
        StaticConfiguration(kind: kind, provider: FlowHistoryTimelineProvider()) { entry in
            FlowHistoryWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Flow History")
        .description("Shows your most recent flow history entry.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Preview
// Note: Widget previews are disabled due to Xcode limitations with widget extensions
// The widget works correctly when added to the home screen after running the app
// To test: Run the main app, then add the widget manually from the home screen

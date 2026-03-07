//
//  FlowHistoryDisplay.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

// MARK: - Output Style Definitions

enum OutputStyle: String, Codable {
    case basic
}

struct BasicOutput: Codable {
    let style: String
    let emoji: String?
    let message: String

    // Custom decoder so AI responses without a "style" field still parse correctly
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style   = (try? c.decode(String.self, forKey: .style)) ?? "basic"
        emoji   = try? c.decode(String.self, forKey: .emoji)
        message = try c.decode(String.self, forKey: .message)
    }

    init(style: String = "basic", emoji: String? = nil, message: String) {
        self.style   = style
        self.emoji   = emoji
        self.message = message
    }
}

// MARK: - Flow History Card View

struct FlowHistoryCard: View {
    let flowHistory: FlowHistory
    let experience: Experience?
    @State private var isExpanded = false
    
    private var outputMessage: String {
        guard let outputString = flowHistory.getOutputAsString() else {
            return "No output available"
        }

        // Try to decode as BasicOutput
        var message: String
        if let basicOutput = try? flowHistory.getOutputAsJSON(BasicOutput.self) {
            // Old bad data: message field itself is a JSON string — re-parse it
            if let nestedData = basicOutput.message.data(using: .utf8),
               let nested = try? JSONDecoder().decode(BasicOutput.self, from: nestedData) {
                message = nested.message
            } else {
                message = basicOutput.message
            }
        } else {
            message = outputString
        }

        // Clean up markdown formatting for better display
        return cleanMarkdown(message)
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
    
    private var displayLines: Int {
        isExpanded ? Int.max : 4
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Message content in rectangle
            Text(outputMessage)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(displayLines)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(.systemGray6))
                )
            
            HStack {
                // Emoji and title at bottom
                if let experience = experience {
                    Text(experience.img)
                        .font(.title3)
                    
                    Text(experience.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(flowHistory.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                // Expand button - show if text is long (either many lines or many characters)
                if outputMessage.count > 200 || outputMessage.components(separatedBy: .newlines).count > 4 {
                    Button(action: {
                        withAnimation {
                            isExpanded.toggle()
                        }
                    }) {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Loading Skeleton View

struct FlowHistorySkeleton: View {
    @State private var opacity: Double = 0.3
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Skeleton message rectangle
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.gray.opacity(opacity))
                    .frame(height: 16)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.gray.opacity(opacity))
                    .frame(width: 200, height: 16)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.gray.opacity(opacity))
                    .frame(width: 180, height: 16)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.gray.opacity(opacity))
                    .frame(width: 150, height: 16)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(.systemGray6))
            )
            
            HStack {
                Circle()
                    .fill(.gray.opacity(opacity))
                    .frame(width: 24, height: 24)
                
                RoundedRectangle(cornerRadius: 4)
                    .fill(.gray.opacity(opacity))
                    .frame(width: 100, height: 16)
                
                Spacer()
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .opacity(0.7)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                opacity = 0.5
            }
        }
    }
}


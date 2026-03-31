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
    case map
    case photo
}

struct BasicOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let sources: [Source]?

    struct Source: Codable {
        let title: String
        let url: String
    }

    // Custom decoder so AI responses without a "style" field still parse correctly
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style   = (try? c.decode(String.self, forKey: .style)) ?? "basic"
        emoji   = try? c.decode(String.self, forKey: .emoji)
        message = try c.decode(String.self, forKey: .message)
        sources = try? c.decode([Source].self, forKey: .sources)
    }

    init(style: String = "basic", emoji: String? = nil, message: String, sources: [Source]? = nil) {
        self.style   = style
        self.emoji   = emoji
        self.message = message
        self.sources = sources
    }
}

struct MapOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let tagline: String?             // short 5–10 word motivational phrase for widget display
    let latitude: Double
    let longitude: Double
    let placeName: String
    let mapSnapshotFilename: String?  // cached static map image in App Group
    let sources: [BasicOutput.Source]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style               = (try? c.decode(String.self, forKey: .style)) ?? "map"
        emoji               = try? c.decode(String.self, forKey: .emoji)
        message             = try c.decode(String.self, forKey: .message)
        tagline             = try? c.decode(String.self, forKey: .tagline)
        latitude            = try c.decode(Double.self, forKey: .latitude)
        longitude           = try c.decode(Double.self, forKey: .longitude)
        placeName           = try c.decode(String.self, forKey: .placeName)
        mapSnapshotFilename = try? c.decode(String.self, forKey: .mapSnapshotFilename)
        sources             = try? c.decode([BasicOutput.Source].self, forKey: .sources)
    }

    init(style: String = "map", emoji: String? = nil, message: String, tagline: String? = nil,
         latitude: Double, longitude: Double, placeName: String,
         mapSnapshotFilename: String? = nil, sources: [BasicOutput.Source]? = nil) {
        self.style               = style
        self.emoji               = emoji
        self.message             = message
        self.tagline             = tagline
        self.latitude            = latitude
        self.longitude           = longitude
        self.placeName           = placeName
        self.mapSnapshotFilename = mapSnapshotFilename
        self.sources             = sources
    }

    func withSnapshot(_ filename: String) -> MapOutput {
        MapOutput(style: style, emoji: emoji, message: message, tagline: tagline,
                  latitude: latitude, longitude: longitude, placeName: placeName,
                  mapSnapshotFilename: filename, sources: sources)
    }
}

struct PhotoOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let imageUrl: String?
    let imageCacheFilename: String?
    let sources: [BasicOutput.Source]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style             = (try? c.decode(String.self, forKey: .style)) ?? "photo"
        emoji             = try? c.decode(String.self, forKey: .emoji)
        message           = try c.decode(String.self, forKey: .message)
        imageUrl          = try? c.decode(String.self, forKey: .imageUrl)
        imageCacheFilename = try? c.decode(String.self, forKey: .imageCacheFilename)
        sources           = try? c.decode([BasicOutput.Source].self, forKey: .sources)
    }

    init(style: String = "photo", emoji: String? = nil, message: String,
         imageUrl: String? = nil, imageCacheFilename: String? = nil, sources: [BasicOutput.Source]? = nil) {
        self.style              = style
        self.emoji              = emoji
        self.message            = message
        self.imageUrl           = imageUrl
        self.imageCacheFilename = imageCacheFilename
        self.sources            = sources
    }

    /// Returns a copy with imageCacheFilename set
    func withCacheFilename(_ filename: String) -> PhotoOutput {
        PhotoOutput(style: style, emoji: emoji, message: message,
                    imageUrl: imageUrl, imageCacheFilename: filename, sources: sources)
    }
}

// MARK: - Flow History Card View

struct FlowHistoryCard: View {
    let flowHistory: FlowHistory
    let experience: Experience?
    let refreshTrigger: Date?

    private var outputMessage: String {
        guard let outputString = flowHistory.getOutputAsString() else {
            return "No output available"
        }
        var message: String
        if let mapOutput = try? flowHistory.getOutputAsJSON(MapOutput.self), mapOutput.latitude != 0 {
            message = mapOutput.message
        } else if let photoOutput = try? flowHistory.getOutputAsJSON(PhotoOutput.self), photoOutput.style == "photo" {
            message = photoOutput.message
        } else if let basicOutput = try? flowHistory.getOutputAsJSON(BasicOutput.self) {
            if let nestedData = basicOutput.message.data(using: .utf8),
               let nested = try? JSONDecoder().decode(BasicOutput.self, from: nestedData) {
                message = nested.message
            } else {
                message = basicOutput.message
            }
        } else {
            message = outputString
        }
        return cleanMarkdown(message)
    }

    private func cleanMarkdown(_ text: String) -> String {
        var s = text
        // Strip leading title line
        if let match = s.range(of: #"^([^#\n][^\n]{2,120})\n\n"#, options: .regularExpression) {
            let candidate = String(s[match]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.hasSuffix(".") && !candidate.hasSuffix("?") && !candidate.hasSuffix("!") && !candidate.hasSuffix(":") {
                s.removeSubrange(match)
            }
        }
        // Strip ## headings per line
        if let regex = try? NSRegularExpression(pattern: #"^#{1,6}\s+"#, options: .anchorsMatchLines) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        s = s.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<!\*)\*([^*]+)\*(?!\*)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        // Strip HTML tags and citation markers
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[\[\d+\]\]"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var tabLabel: String {
        experience?.title ?? flowHistory.title
    }

    private var relativeTime: String {
        let now = refreshTrigger ?? Date()
        // If the run time is in the future (skew) or very fresh, just say "now"
        if flowHistory.timeRun >= now.addingTimeInterval(-1) {
            return "just now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: flowHistory.timeRun, relativeTo: now)
    }

    private var chipLabel: String {
        let emoji = experience?.img ?? ""
        let title = experience?.title ?? flowHistory.title
        return emoji.isEmpty ? title : "\(emoji) \(title)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: "373737"))

            // Content — indented to leave room for the chevron on the right
            VStack(alignment: .leading, spacing: 0) {
                // Time row
                Text(relativeTime)
                    .font(.custom("Lexend-Regular", size: 11))
                    .foregroundStyle(Color(hex: "6d6d6d"))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 20)
                    .padding(.trailing, 36)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                // Output text — truncated to 3 lines
                Text(outputMessage)
                    .font(.custom("Lexend-Regular", size: 14))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 20)
                    .padding(.trailing, 36)
                    .padding(.bottom, 18)
            }

            // Right chevron — centered across the full card height
            Image(systemName: "chevron.right")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.35))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 16)
        }
        // Tab label chip — top left, same style as ExperienceDetailSheet
        .overlay(alignment: .topLeading) {
            Text(chipLabel)
                .font(.custom("Lexend-Regular", size: 13))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(hex: "444444"), in: RoundedRectangle(cornerRadius: 5))
                .offset(x: 16, y: -8)
        }
        .padding(.top, 14)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Loading Skeleton View

struct FlowHistorySkeleton: View {
    var experience: Experience? = nil
    @State private var opacity: Double = 0.15

    private var chipLabel: String? {
        guard let exp = experience else { return nil }
        return exp.img.isEmpty ? exp.title : "\(exp.img) \(exp.title)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: "373737"))

            VStack(alignment: .leading, spacing: 10) {
                // 3 Body lines
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(hex: "d9d9d9").opacity(opacity))
                        .frame(maxWidth: .infinity)
                        .frame(height: 16)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
            .padding(.bottom, 20)
        }
        .overlay(alignment: .topLeading) {
            if let label = chipLabel {
                Text(label)
                    .font(.custom("Lexend-Regular", size: 13))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(hex: "444444"), in: RoundedRectangle(cornerRadius: 5))
                    .offset(x: 16, y: -8)
            } else {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(hex: "444444").opacity(opacity * 2))
                    .frame(width: 110, height: 26)
                    .offset(x: 16, y: -8)
            }
        }
        .padding(.top, 14)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                opacity = 0.35
            }
        }
    }
}


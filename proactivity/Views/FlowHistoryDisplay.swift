//
//  FlowHistoryDisplay.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData
import UIKit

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
    let tagline: String?
    let placeName: String
    let shortName: String?
    let latitude: Double?             // resolved via MKLocalSearch after save
    let longitude: Double?
    let mapSnapshotFilename: String?  // cached Apple Maps snapshot in App Group
    let placePhotoUrl: String?        // Google Places photo URL (from server)
    let placePhotoFilename: String?   // cached Google Places photo in App Group
    let imageTitle: String?          // name of place/app for widget
    let shortCaption: String?        // max 6 words for widget
    let sources: [BasicOutput.Source]?

    var displayName: String { shortName ?? placeName }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style               = (try? c.decode(String.self, forKey: .style)) ?? "map"
        emoji               = try? c.decode(String.self, forKey: .emoji)
        message             = try c.decode(String.self, forKey: .message)
        tagline             = try? c.decode(String.self, forKey: .tagline)
        placeName           = try c.decode(String.self, forKey: .placeName)
        shortName           = try? c.decode(String.self, forKey: .shortName)
        latitude            = try? c.decode(Double.self, forKey: .latitude)
        longitude           = try? c.decode(Double.self, forKey: .longitude)
        mapSnapshotFilename = try? c.decode(String.self, forKey: .mapSnapshotFilename)
        placePhotoUrl       = try? c.decode(String.self, forKey: .placePhotoUrl)
        placePhotoFilename  = try? c.decode(String.self, forKey: .placePhotoFilename)
        imageTitle          = try? c.decode(String.self, forKey: .imageTitle)
        shortCaption        = try? c.decode(String.self, forKey: .shortCaption)
        sources             = try? c.decode([BasicOutput.Source].self, forKey: .sources)
    }

    init(style: String = "map", emoji: String? = nil, message: String, tagline: String? = nil,
         placeName: String, shortName: String? = nil, latitude: Double? = nil, longitude: Double? = nil,
         mapSnapshotFilename: String? = nil, placePhotoUrl: String? = nil,
         placePhotoFilename: String? = nil, imageTitle: String? = nil, shortCaption: String? = nil, sources: [BasicOutput.Source]? = nil) {
        self.style               = style
        self.emoji               = emoji
        self.message             = message
        self.tagline             = tagline
        self.placeName           = placeName
        self.shortName           = shortName
        self.latitude            = latitude
        self.longitude           = longitude
        self.mapSnapshotFilename = mapSnapshotFilename
        self.placePhotoUrl       = placePhotoUrl
        self.placePhotoFilename  = placePhotoFilename
        self.imageTitle          = imageTitle
        self.shortCaption        = shortCaption
        self.sources             = sources
    }

    func withCoordinates(latitude: Double, longitude: Double) -> MapOutput {
        MapOutput(style: style, emoji: emoji, message: message, tagline: tagline,
                  placeName: placeName, shortName: shortName, latitude: latitude, longitude: longitude,
                  mapSnapshotFilename: mapSnapshotFilename, placePhotoUrl: placePhotoUrl,
                  placePhotoFilename: placePhotoFilename, imageTitle: imageTitle, shortCaption: shortCaption, sources: sources)
    }

    func withSnapshot(_ filename: String) -> MapOutput {
        MapOutput(style: style, emoji: emoji, message: message, tagline: tagline,
                  placeName: placeName, shortName: shortName, latitude: latitude, longitude: longitude,
                  mapSnapshotFilename: filename, placePhotoUrl: placePhotoUrl,
                  placePhotoFilename: placePhotoFilename, imageTitle: imageTitle, shortCaption: shortCaption, sources: sources)
    }

    func withPlacePhoto(_ filename: String) -> MapOutput {
        MapOutput(style: style, emoji: emoji, message: message, tagline: tagline,
                  placeName: placeName, shortName: shortName, latitude: latitude, longitude: longitude,
                  mapSnapshotFilename: mapSnapshotFilename, placePhotoUrl: placePhotoUrl,
                  placePhotoFilename: filename, imageTitle: imageTitle, shortCaption: shortCaption, sources: sources)
    }
}

struct PhotoOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let imageQuery: String?
    let imageQueryFallback: String?
    let imageUrl: String?
    let imageCacheFilename: String?
    let imageTitle: String?
    let shortCaption: String?
    let sources: [BasicOutput.Source]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style               = (try? c.decode(String.self, forKey: .style)) ?? "photo"
        emoji               = try? c.decode(String.self, forKey: .emoji)
        message             = try c.decode(String.self, forKey: .message)
        imageQuery          = try? c.decode(String.self, forKey: .imageQuery)
        imageQueryFallback  = try? c.decode(String.self, forKey: .imageQueryFallback)
        imageUrl            = try? c.decode(String.self, forKey: .imageUrl)
        imageCacheFilename  = try? c.decode(String.self, forKey: .imageCacheFilename)
        imageTitle          = try? c.decode(String.self, forKey: .imageTitle)
        shortCaption       = try? c.decode(String.self, forKey: .shortCaption)
        sources            = try? c.decode([BasicOutput.Source].self, forKey: .sources)
    }

    init(style: String = "photo", emoji: String? = nil, message: String,
         imageQuery: String? = nil, imageQueryFallback: String? = nil,
         imageUrl: String? = nil, imageCacheFilename: String? = nil,
         imageTitle: String? = nil, shortCaption: String? = nil, sources: [BasicOutput.Source]? = nil) {
        self.style               = style
        self.emoji               = emoji
        self.message             = message
        self.imageQuery          = imageQuery
        self.imageQueryFallback  = imageQueryFallback
        self.imageUrl            = imageUrl
        self.imageCacheFilename  = imageCacheFilename
        self.imageTitle          = imageTitle
        self.shortCaption        = shortCaption
        self.sources             = sources
    }

    func withCacheFilename(_ filename: String) -> PhotoOutput {
        PhotoOutput(style: style, emoji: emoji, message: message,
                    imageQuery: imageQuery, imageQueryFallback: imageQueryFallback,
                    imageUrl: imageUrl, imageCacheFilename: filename,
                    imageTitle: imageTitle, shortCaption: shortCaption, sources: sources)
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
        if let mapOutput = try? flowHistory.getOutputAsJSON(MapOutput.self), !mapOutput.placeName.isEmpty {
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

    private var previewImage: UIImage? {
        if let mapOut = try? flowHistory.getOutputAsJSON(MapOutput.self), !mapOut.placeName.isEmpty {
            // Card always shows the Apple Maps snapshot
            if let filename = mapOut.mapSnapshotFilename,
               let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) {
                return UIImage(contentsOfFile: url.path)
            }
        }
        if let photoOut = try? flowHistory.getOutputAsJSON(PhotoOutput.self),
           photoOut.style == "photo",
           let filename = photoOut.imageCacheFilename,
           let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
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
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.75),
                            .init(color: Color(white: 0.3).opacity(0.18), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Colored gradient border
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: Color(hex: experience?.colorHex ?? "#444444").opacity(0.8), location: 0.0),
                            .init(color: Color(hex: experience?.colorHex ?? "#444444").opacity(0.3), location: 0.2),
                            .init(color: .clear, location: 0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.8, y: 0.8)
                    ),
                    lineWidth: 1.0
                )

            // Content
            VStack(alignment: .leading, spacing: 0) {
                // Image preview if any
                if let img = previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 120)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, 10)
                }

                // Place name for map results
                if let mapOut = try? flowHistory.getOutputAsJSON(MapOutput.self), !mapOut.placeName.isEmpty {
                    Text(mapOut.displayName)
                        .font(.custom("Platypi", size: 13).italic().weight(.medium))
                        .foregroundStyle(Color(white: 0.6))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                }

                // Image title for photo results
                if let photoOut = try? flowHistory.getOutputAsJSON(PhotoOutput.self),
                   photoOut.style == "photo",
                   let title = photoOut.imageTitle, !title.isEmpty {
                    Text(title)
                        .font(.custom("Platypi", size: 13).italic().weight(.medium))
                        .foregroundStyle(Color(white: 0.6))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, previewImage == nil ? 16 : 0)
                        .padding(.bottom, 6)
                }

                // Output text — truncated to 3 lines
                let isPhotoOutput = (try? flowHistory.getOutputAsJSON(PhotoOutput.self))?.style == "photo"
                Text(outputMessage)
                    .font(previewImage == nil && !isPhotoOutput ? .custom("Platypi", size: 14).italic() : .custom("Lexend-Regular", size: 14))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, (previewImage == nil && (try? flowHistory.getOutputAsJSON(MapOutput.self)) == nil && (try? flowHistory.getOutputAsJSON(PhotoOutput.self))?.imageTitle == nil) ? 14 : 0)
                    .padding(.bottom, 14)
                
                // Footer
                HStack(alignment: .center, spacing: 6) {
                    if let exp = experience {
                        Text(exp.img.isEmpty ? "" : exp.img + "\u{FE0E}")
                            .font(.custom("NotoEmoji-Regular", size: 14))
                            .fontWeight(.black)
                            .foregroundStyle(Color(hex: exp.colorHex ?? "#FF8F1F"))
                        Text(exp.title.uppercased())
                            .font(.custom("Lexend-Regular", size: 10).weight(.semibold))
                            .foregroundStyle(Color(hex: exp.colorHex ?? "#6d6d6d").opacity(0.8))
                            .tracking(1.5)
                    }

                    Spacer()

                    Text(relativeTime)
                        .font(.custom("Platypi", size: 11).italic().weight(.light))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
        }
        .padding(.top, 10)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Loading Skeleton View

struct FlowHistorySkeleton: View {
    var experience: Experience? = nil
    @State private var opacity: Double = 0.15

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.75),
                            .init(color: Color(white: 0.3).opacity(0.15), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            
            // Faint gradient border
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: Color(hex: experience?.colorHex ?? "#d9d9d9").opacity(0.65), location: 0.0),
                            .init(color: Color(hex: experience?.colorHex ?? "#d9d9d9").opacity(0.2), location: 0.2),
                            .init(color: .clear, location: 0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.8, y: 0.8)
                    ),
                    lineWidth: 1.0
                )

            VStack(alignment: .leading, spacing: 0) {
                let visualCategories: Set<String> = ["touch_grass", "side_quest", "gym_rat"]
                let likelyHasVisual = experience.map { visualCategories.contains($0.category ?? "") } ?? true
                
                // Image/Map Placeholder - only if likely to have one
                if likelyHasVisual {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: "d9d9d9").opacity(opacity))
                        .frame(maxWidth: .infinity)
                        .frame(height: 120)
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, 12)
                }

                // 3 Body lines
                VStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(hex: "d9d9d9").opacity(opacity))
                            .frame(maxWidth: .infinity)
                            .frame(height: 16)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, likelyHasVisual ? 0 : 22)
                .padding(.bottom, 20)

                // Footer Placeholder
                HStack(alignment: .center, spacing: 6) {
                    if let exp = experience {
                        Text(exp.img.isEmpty ? "" : exp.img + "\u{FE0E}")
                            .font(.custom("NotoEmoji-Regular", size: 14))
                            .fontWeight(.black)
                            .foregroundStyle(Color(hex: exp.colorHex ?? "#FF8F1F"))
                        Text(exp.title.uppercased())
                            .font(.custom("Lexend-Regular", size: 10).weight(.semibold))
                            .foregroundStyle(Color(hex: exp.colorHex ?? "#6d6d6d").opacity(0.8))
                            .tracking(1.5)
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "d9d9d9").opacity(opacity * 2))
                            .frame(width: 100, height: 14)
                    }
                    
                    Spacer()
                    
                    // Always show "running..." or skeleton for age
                    Text("Running...")
                        .font(.custom("Platypi", size: 11).italic().weight(.light))
                        .foregroundStyle(Color(hex: "6d6d6d").opacity(opacity * 3))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .padding(.top, 10)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                opacity = 0.35
            }
        }
    }
}


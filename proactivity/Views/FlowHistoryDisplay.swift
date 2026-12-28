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
    var sections: [ResultSection]? = nil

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
        sections = try? c.decode([ResultSection].self, forKey: .sections)
    }

    init(style: String = "basic", emoji: String? = nil, message: String, sources: [Source]? = nil,
         sections: [ResultSection]? = nil) {
        self.style   = style
        self.emoji   = emoji
        self.message = message
        self.sources = sources
        self.sections = sections
    }
}

struct MapOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let tagline: String?
    let placeName: String
    let shortName: String?
    var latitude: Double?             // resolved via MKLocalSearch after save
    var longitude: Double?
    var mapSnapshotFilename: String?  // cached Apple Maps snapshot in App Group
    let placePhotoUrl: String?        // Google Places photo URL (from server)
    var placePhotoFilename: String?   // cached Google Places photo in App Group
    let imageTitle: String?          // name of place/app for widget
    let shortCaption: String?        // max 6 words for widget
    let sources: [BasicOutput.Source]?
    var sections: [ResultSection]? = nil
    var placeAddress: String? = nil   // from Google Places
    var distanceMiles: Double? = nil  // from the user when the result was made

    var displayName: String { shortName ?? placeName }

    /// "14 Witherspoon St, Princeton · 0.5 miles"
    var addressLine: String {
        let distance = distanceMiles.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) \($0 == 1 ? "mile" : "miles")" }
        return [placeAddress, distance].compactMap { $0 }.joined(separator: " · ")
    }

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
        sections            = try? c.decode([ResultSection].self, forKey: .sections)
        placeAddress        = try? c.decode(String.self, forKey: .placeAddress)
        distanceMiles       = try? c.decode(Double.self, forKey: .distanceMiles)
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
        var copy = self
        copy.latitude = latitude
        copy.longitude = longitude
        return copy
    }

    func withSnapshot(_ filename: String) -> MapOutput {
        var copy = self
        copy.mapSnapshotFilename = filename
        return copy
    }

    func withPlacePhoto(_ filename: String) -> MapOutput {
        var copy = self
        copy.placePhotoFilename = filename
        return copy
    }
}

struct PhotoOutput: Codable {
    let style: String
    let emoji: String?
    let message: String
    let imageQuery: String?
    let imageQueryFallback: String?
    var imageUrl: String?
    var imageCacheFilename: String?
    let imageTitle: String?
    let shortCaption: String?
    let sources: [BasicOutput.Source]?
    var sections: [ResultSection]? = nil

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
        sections           = try? c.decode([ResultSection].self, forKey: .sections)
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
        var copy = self
        copy.imageCacheFilename = filename
        return copy
    }
}

// MARK: - Flow History Card View

/// One card in the Home feed. It shows a loading state while `flowHistory` is nil and turns
/// into the result in place, so the border and footer never move to a different card.
struct FlowHistoryCard: View {
    let flowHistory: FlowHistory?
    let experience: Experience?
    let refreshTrigger: Date?
    /// Whether the loading state should leave room for an image.
    var expectsImage = false

    private var accent: Color { Color(hex: experience?.colorHex ?? "#444444") }

    private var statusLabel: String {
        guard let flowHistory else { return "Running..." }
        let now = refreshTrigger ?? Date()
        // If the run time is in the future (skew) or very fresh, just say "now"
        if flowHistory.timeRun >= now.addingTimeInterval(-1) {
            return "just now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: flowHistory.timeRun, relativeTo: now)
    }

    /// The loading bars leave before the text appears, so the two never overlap.
    private var contentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.1)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let flowHistory {
                    FlowHistoryCardContent(flowHistory: flowHistory)
                        .transition(contentTransition)
                } else {
                    FlowHistoryLoadingContent(expectsImage: expectsImage)
                        .transition(contentTransition)
                }
            }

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

                Text(statusLabel)
                    .font(.custom("Platypi", size: 11).italic().weight(.light))
                    .foregroundStyle(Color(hex: "6d6d6d"))
                    .contentTransition(.opacity)
                    .geometryGroup()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .background {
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
                            .init(color: accent.opacity(0.8), location: 0.0),
                            .init(color: accent.opacity(0.3), location: 0.2),
                            .init(color: .clear, location: 0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.8, y: 0.8)
                    ),
                    lineWidth: 1.0
                )
        }
        .padding(.top, 10)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Card Result Content

/// Shows only the main line of a result, chosen the same way as in the small widgets.
/// The rest is in the detail sheet.
struct FlowHistoryCardContent: View {
    let flowHistory: FlowHistory

    private enum Preview {
        case line(String)
        case items([ResultSection])
        case place(name: String, caption: String)
    }

    private var preview: Preview {
        if let mapOut = try? flowHistory.getOutputAsJSON(MapOutput.self), !mapOut.placeName.isEmpty {
            return .place(name: mapOut.displayName, caption: caption(mapOut.shortCaption, orFrom: mapOut.message))
        }
        if let photoOut = try? flowHistory.getOutputAsJSON(PhotoOutput.self), photoOut.style == "photo" {
            return .place(name: photoOut.imageTitle ?? "", caption: caption(photoOut.shortCaption, orFrom: photoOut.message))
        }
        guard let basicOutput = try? flowHistory.getOutputAsJSON(BasicOutput.self) else {
            return .line(firstParagraph(flowHistory.getOutputAsString() ?? "No output available"))
        }
        let sections = basicOutput.sections ?? []
        let items = sections.filter { $0.kind == .item }
        if !items.isEmpty {
            return .items(Array(items.prefix(2)))
        }
        if let headline = sections.first(where: { $0.kind == .headline }) {
            return .line(headline.text)
        }
        if let nestedData = basicOutput.message.data(using: .utf8),
           let nested = try? JSONDecoder().decode(BasicOutput.self, from: nestedData) {
            return .line(firstParagraph(nested.message))
        }
        return .line(firstParagraph(basicOutput.message))
    }

    private func caption(_ caption: String?, orFrom message: String) -> String {
        if let caption, !caption.isEmpty { return caption }
        return firstParagraph(message)
    }

    private func firstParagraph(_ text: String) -> String {
        let cleaned = cleanMarkdown(text)
        guard let blankLine = cleaned.range(of: #"\n\s*\n"#, options: .regularExpression) else { return cleaned }
        return String(cleaned[..<blankLine.lowerBound])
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
        // Strip HTML tags and citation markers
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[\[\d+\]\]"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var previewImage: UIImage? {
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

    var body: some View {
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

            Group {
                switch preview {
                case .line(let text):
                    mainText(text)
                        .lineLimit(3)

                case .items(let items):
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(items, id: \.self) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                mainText(item.title ?? item.text)
                                    .lineLimit(2)
                                if let detail = item.shortTime.isEmpty ? item.place : item.shortTime {
                                    grayText(detail)
                                }
                            }
                        }
                    }

                case .place(let name, let caption):
                    VStack(alignment: .leading, spacing: 4) {
                        if !name.isEmpty { grayText(name) }
                        mainText(caption)
                            .lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, previewImage == nil ? 14 : 0)
            .padding(.bottom, 14)
        }
    }

    private func mainText(_ text: String) -> some View {
        Text(text)
            .font(.custom("Platypi", size: 14).italic())
            .foregroundStyle(.white)
            .lineSpacing(4)
    }

    private func grayText(_ text: String) -> some View {
        Text(text)
            .font(.custom("Lexend-Regular", size: 11))
            .foregroundStyle(Color(white: 0.6))
            .lineLimit(1)
    }
}

// MARK: - Card Loading Content

/// Placeholder bars sized with the same fonts as the result, so the card is about as tall
/// as the finished one at any text size.
struct FlowHistoryLoadingContent: View {
    let expectsImage: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if expectsImage {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white)
                    .frame(height: 120)
                    .padding(.horizontal, -4)
                    .padding(.top, 16)
                    .padding(.bottom, 10)

                bar(font: .custom("Lexend-Regular", size: 11), trailingInset: 180)
                    .padding(.bottom, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(expectsImage ? [90] : [0, 110], id: \.self) { inset in
                    bar(font: .custom("Platypi", size: 14).italic(), trailingInset: inset)
                }
            }
            .padding(.top, expectsImage ? 0 : 14)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 20)
        .phaseAnimator([0.09, 0.2]) { content, opacity in
            content.opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 1.1)
        }
        // Keeps the slow pulse from also animating the bars' position when the card moves
        .geometryGroup()
        .accessibilityHidden(true)
    }

    private func bar(font: Font, trailingInset: CGFloat) -> some View {
        Text(" ")
            .font(font)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(.white)
                    .padding(.vertical, 3)
                    .padding(.trailing, trailingInset)
            }
    }
}

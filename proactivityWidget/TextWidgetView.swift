//
//  TextWidgetView.swift
//  proactivityWidget
//

import WidgetKit
import SwiftUI

struct FlowHistoryWidgetView: View {
    let flowHistory: FlowHistoryWidgetData
    let family: WidgetFamily

    private var maxFontSize: CGFloat {
        switch family {
        case .systemSmall:  return 14
        case .systemMedium: return 22
        default:            return 38
        }
    }
    private let minFontSize: CGFloat = 9

    private var hPad: CGFloat {
        switch family {
        case .systemSmall:  return 24
        case .systemMedium: return 24
        default:            return 28
        }
    }
    private var vPad: CGFloat {
        switch family {
        case .systemSmall:  return 16
        case .systemMedium: return 12
        default:            return 16
        }
    }
    private var gradHeight: CGFloat { 18 }
    private var nameHeight: CGFloat { 16 }

    private var textAlign: TextAlignment {
        family == .systemLarge ? .center : .leading
    }
    private var frameAlign: Alignment {
        switch family {
        case .systemSmall:  return .topLeading
        case .systemMedium: return .leading
        default:            return .center
        }
    }

    // MARK: - Markdown parsing

    private enum TextStyle { case plain, bold }
    private struct Segment { let text: String; let style: TextStyle }

    private func parseSegments(_ input: String) -> [Segment] {
        var text = input

        // Strip leading title
        var lines = text.components(separatedBy: "\n")
        if let titleIdx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let titleLine = lines[titleIdx].trimmingCharacters(in: .whitespaces)
            let nextIdx = titleIdx + 1
            let followedByBlank = nextIdx < lines.count && lines[nextIdx].trimmingCharacters(in: .whitespaces).isEmpty
            let isListItem = titleLine.hasPrefix("•") || titleLine.hasPrefix("-") || titleLine.hasPrefix("* ")
            if followedByBlank && !isListItem && titleLine.count <= 120 && !titleLine.hasSuffix(".") && !titleLine.hasSuffix("?") && !titleLine.hasSuffix("!") {
                lines.removeSubrange(titleIdx...nextIdx)
                text = lines.joined(separator: "\n")
            }
        }

        // Strip HTML and citations
        if let aRegex = try? NSRegularExpression(pattern: #"<a\s+href="[^"]*"[^>]*>([^<]+)</a>"#) {
            text = aRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
        }
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[\[\d+\]\]"#, with: "", options: .regularExpression)

        // Convert ## to **bold**
        if let headingRegex = try? NSRegularExpression(pattern: #"^#{1,6}\s+(.*)"#, options: .anchorsMatchLines) {
            text = headingRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "**$1**")
        }

        // Parse inline markdown
        var segments: [Segment] = []
        var i = text.startIndex
        while i < text.endIndex {
            if text[i...].hasPrefix("***"),
               let close = text.range(of: "***", range: text.index(i, offsetBy: 3)..<text.endIndex) {
                segments.append(Segment(text: String(text[text.index(i, offsetBy: 3)..<close.lowerBound]), style: .bold))
                i = close.upperBound; continue
            }
            if text[i...].hasPrefix("**"),
               let close = text.range(of: "**", range: text.index(i, offsetBy: 2)..<text.endIndex) {
                segments.append(Segment(text: String(text[text.index(i, offsetBy: 2)..<close.lowerBound]), style: .bold))
                i = close.upperBound; continue
            }
            if text[i...].hasPrefix("*"),
               let close = text.range(of: "*", range: text.index(i, offsetBy: 1)..<text.endIndex) {
                segments.append(Segment(text: String(text[text.index(i, offsetBy: 1)..<close.lowerBound]), style: .plain))
                i = close.upperBound; continue
            }
            var j = i
            while j < text.endIndex && text[j] != "*" { j = text.index(after: j) }
            if j > i { segments.append(Segment(text: String(text[i..<j]), style: .plain)) }
            if j < text.endIndex { j = text.index(after: j) }
            i = j
        }

        return segments.isEmpty ? [Segment(text: text, style: .plain)] : segments
    }

    private func buildAttributed(size: CGFloat) -> AttributedString {
        var result = AttributedString()
        for seg in parseSegments(flowHistory.outputMessage) {
            var part = AttributedString(seg.text)
            // Use a thinner base weight (regular) for that high-end look across ALL sizes
            part.font = seg.style == .bold
                ? Font.custom("Platypi", size: size).italic().weight(.bold)
                : Font.custom("Platypi", size: size).italic().weight(.regular)
            result += part
        }
        return result
    }

    private func textView(size: CGFloat, width: CGFloat, height: CGFloat? = nil) -> some View {
        Text(buildAttributed(size: size))
            .lineSpacing(family == .systemSmall ? -9 : -4)
            .kerning(family == .systemSmall ? -0.2 : 0) // Tighten horizontal tracking for that high-end look
            .multilineTextAlignment(textAlign)
            .foregroundStyle(Color(white: 0.1))
            .frame(width: width, height: height, alignment: frameAlign)
            .fixedSize(horizontal: false, vertical: height == nil)
    }

    /// The whole result as one block of text, sized to fit
    private var plainText: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ViewThatFits(in: .vertical) {
                textView(size: maxFontSize, width: w)
                textView(size: maxFontSize - 1, width: w)
                textView(size: maxFontSize - 2, width: w)
                textView(size: maxFontSize - 3, width: w)
                textView(size: maxFontSize * 0.95, width: w)
                textView(size: maxFontSize * 0.9, width: w)
                textView(size: maxFontSize * 0.85, width: w)
                textView(size: maxFontSize * 0.8, width: w)
                textView(size: 11, width: w)
                textView(size: 10, width: w)
                textView(size: 9, width: w)
                textView(size: 9, width: w, height: h)
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlign)
        }
        .padding(.horizontal, hPad)
        .padding(.top, vPad)
        .padding(.bottom, (family == .systemSmall ? 26 : 32) + 2)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let content = SectionedWidgetContent(sections: flowHistory.sections, family: family) {
                content
                    .padding(.horizontal, family == .systemSmall ? 18 : 22)
                    .padding(.top, family == .systemSmall ? 14 : 12)
                    .padding(.bottom, (family == .systemSmall ? 26 : 32) + 4)
            } else {
                plainText
            }

            // Bottom bar box with localized background
            VStack(spacing: 0) {
                let totalGrayHeight: CGFloat = family == .systemSmall ? 26 : 32

                ZStack(alignment: .bottom) {
                    // 1. Background Layer: Full-height softer gradient using the space downwards
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: Color(white: 0.76).opacity(0.3), location: 0.2),
                            .init(color: Color(white: 0.76), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: totalGrayHeight)

                    // 2. Content centered in that total gray area
                    HStack(spacing: 4) {
                        Text(flowHistory.experienceEmoji + "\u{FE0E}")
                            .font(.custom("NotoEmoji-Regular", size: 8))
                            .fontWeight(.black)
                        
                        Text(flowHistory.experienceTitle)
                            .font(.custom("Lexend", size: family == .systemSmall ? 9 : 10))
                            .fontWeight(.medium)
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(white: 0.35))
                    .frame(maxWidth: .infinity)
                    .frame(height: totalGrayHeight) // Perfectly centered vertically!
                }
            }
        }
    }
}

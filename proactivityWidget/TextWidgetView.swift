//
//  TextWidgetView.swift
//  proactivityWidget
//

import WidgetKit
import SwiftUI

// MARK: - Text Widget View

/// Default widget view — renders AI markdown text with a decorative emoji.
struct FlowHistoryWidgetView: View {
    let flowHistory: FlowHistoryWidgetData
    let family: WidgetFamily

    private var displayEmoji: String { flowHistory.outputEmoji ?? "📝" }
    private var emojiFontSize: CGFloat { family == .systemSmall ? 49 : family == .systemMedium ? 65 : 90 }
    // Pts that clip off the right edge — increase to push emoji further right
    private var emojiRightClip: CGFloat { family == .systemSmall ? 25 : family == .systemMedium ? 28 : 35 }
    private let minFontSize: CGFloat = 8
    private var maxFontSize: CGFloat { family == .systemSmall ? 28 : 36 }
    private var hPad: CGFloat { family == .systemSmall ? 4 : family == .systemMedium ? 8 : 16 }
    private var vPad: CGFloat { family == .systemSmall ? 2 : family == .systemMedium ? 5 : 14 }

    // Clean and render markdown — matches the app's AppMarkdownText behaviour:
    // leading title stripped, ## headings bolded (same size for widget constraints),
    // **bold** / *italic* rendered inline, HTML/cite tags removed.
    private var parsedMessage: AttributedString {
        var text = flowHistory.outputMessage

        // Strip leading title (first non-empty line followed by a blank line,
        // not ending with sentence punctuation)
        var lines = text.components(separatedBy: "\n")
        if let titleIdx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let titleLine = lines[titleIdx].trimmingCharacters(in: .whitespaces)
            let nextIdx = titleIdx + 1
            let followedByBlank = nextIdx < lines.count && lines[nextIdx].trimmingCharacters(in: .whitespaces).isEmpty
            let looksLikeTitle = titleLine.count <= 120
                && !titleLine.hasPrefix("##")
                && !titleLine.hasPrefix("-")
                && !titleLine.hasSuffix(".")
                && !titleLine.hasSuffix("?")
                && !titleLine.hasSuffix("!")
            if followedByBlank && looksLikeTitle {
                lines.removeSubrange(titleIdx...nextIdx)
                text = lines.joined(separator: "\n")
            }
        }

        // Convert ## heading lines → **bold content** (same size, bold weight)
        if let headingRegex = try? NSRegularExpression(pattern: #"^#{1,6}\s+(.*)"#, options: .anchorsMatchLines) {
            text = headingRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: "**$1**"
            )
        }

        // Strip HTML tags (<cite>, <a>, etc.) keeping inner text
        if let aRegex = try? NSRegularExpression(pattern: #"<a\s+href="[^"]*"[^>]*>([^<]+)</a>"#) {
            text = aRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
        }
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        // Strip citation markers [[N]] — app-only interactivity, not needed in widget
        text = text.replacingOccurrences(of: #"\[\[\d+\]\]"#, with: "", options: .regularExpression)

        return (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }

    // Full text at a given size — fixedSize so ViewThatFits can measure its natural height
    private func fullText(size: CGFloat, width: CGFloat) -> some View {
        Text(parsedMessage)
            .font(.custom("Lexend", size: size, relativeTo: .body))
            .foregroundStyle(Color.black)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        GeometryReader { geo in
            let hPad = hPad
            let vPad = vPad
            let contentW = geo.size.width - 2 * hPad
            let contentH = geo.size.height - 2 * vPad
            let emojiSize = emojiFontSize
            let emojiX = geo.size.width - emojiSize / 2 + emojiRightClip
            let emojiY = emojiSize / 2 + 5
            let moreH = minFontSize * 1.6

            ZStack(alignment: .topLeading) {
                // ViewThatFits tries each font size in order — first that fits wins.
                // The fallback (clipped + "more") always fits, so it's guaranteed used
                // only when the full text genuinely can't fit at any font size.
                ViewThatFits(in: .vertical) {
                    fullText(size: maxFontSize, width: contentW)
                    fullText(size: 22, width: contentW)
                    fullText(size: 16, width: contentW)
                    fullText(size: minFontSize, width: contentW)

                    // Fallback: clipped text with "more" anchored to the clip edge, not the frame
                    Text(parsedMessage)
                        .font(.custom("Lexend", size: minFontSize, relativeTo: .body))
                        .foregroundStyle(Color.black)
                        .frame(width: contentW, height: contentH, alignment: .topLeading)
                        .clipped()
                        .overlay(alignment: .bottomTrailing) {
                            HStack(spacing: -6) {
                                LinearGradient(
                                    colors: [.clear, Color(white: 0.92)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: 26, height: moreH)
                                Text("more")
                                    .font(.custom("Lexend", size: minFontSize, relativeTo: .body))
                                    .foregroundStyle(Color(white: 0.4))
                                    .frame(height: moreH)
                                    .padding(.horizontal, 4)
                                    .background(Color(white: 0.92), in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                }
                // Outer frame centers short text vertically;
                // the fallback already fills contentH so centering is a no-op for it
                .frame(width: contentW, height: contentH, alignment: .center)
                .clipped()
                .padding(.horizontal, hPad)
                .padding(.vertical, vPad)

                // Decorative emoji — top-right, partially clipped by widget edge
                Text(displayEmoji)
                    .font(.system(size: emojiSize))
                    .opacity(0.5)
                    .rotationEffect(.degrees(6.85))
                    .position(x: emojiX, y: emojiY)
            }
        }
    }
}

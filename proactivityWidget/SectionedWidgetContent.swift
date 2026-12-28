//
//  SectionedWidgetContent.swift
//  proactivityWidget
//
//  Text widget layouts for results that come in sections: a list of events,
//  a message to send, or a bold statement.
//

import WidgetKit
import SwiftUI

struct SectionedWidgetContent: View {
    private enum Layout {
        case list([ResultSection])
        case message(headline: String, message: ResultSection)
        case statement(headline: String, detail: ResultSection?)
    }

    private let layout: Layout
    private let family: WidgetFamily

    /// Nil when the result has no sections, or is one piece of text such as a poem
    init?(sections: [ResultSection]?, family: WidgetFamily) {
        guard let sections else { return nil }
        let items = sections.filter { $0.kind == .item }
        let headline = sections.first { $0.kind == .headline }?.text
        if !items.isEmpty {
            layout = .list(items)
        } else if let headline, let message = sections.first(where: { $0.kind == .copy }) {
            layout = .message(headline: headline, message: message)
        } else if let headline {
            layout = .statement(headline: headline, detail: sections.first { $0.kind == .text })
        } else {
            return nil
        }
        self.family = family
    }

    private var isSmall: Bool { family == .systemSmall }
    private var isLarge: Bool { family == .systemLarge }

    var body: some View {
        content
            .multilineTextAlignment(isLarge ? .center : .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLarge ? .center : .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch layout {
        case .list(let items):
            list(items)

        case .message(let headline, let message):
            if isSmall {
                serif(headline, size: 16, lines: 6, bold: true, minScale: 0.5)
            } else {
                VStack(alignment: isLarge ? .center : .leading, spacing: isLarge ? 14 : 5) {
                    serif(headline, size: isLarge ? 23 : 15, lines: isLarge ? 4 : 2, bold: true)
                    serif("“\(message.text)”", size: isLarge ? 14 : 11, lines: isLarge ? 8 : 3, minScale: isLarge ? 0.6 : 0.9)
                }
            }

        case .statement(let headline, let detail):
            if isLarge, let detail {
                // Shrink the headline before cutting the text under it, then drop to its first sentence
                ViewThatFits(in: .vertical) {
                    statement(headline, size: 31, detail: detail.richText)
                    statement(headline, size: 27, detail: detail.richText)
                    statement(headline, size: 23, detail: detail.richText)
                    statement(headline, size: 27, detail: firstSentence(of: detail))
                    statement(headline, size: 23, detail: firstSentence(of: detail))
                    statement(headline, size: 19, detail: firstSentence(of: detail))
                    statement(headline, size: 19, detail: firstSentence(of: detail), isFixed: false)
                }
            } else if isLarge {
                serif(headline, size: 31, lines: 6, bold: true, minScale: 0.5)
            } else {
                serif(headline, size: isSmall ? 17 : 23, lines: 6, bold: true, minScale: 0.5)
            }
        }
    }

    private func statement(_ headline: String, size: CGFloat, detail: AttributedString, isFixed: Bool = true) -> some View {
        VStack(spacing: 0) {
            serif(headline, size: size, lines: 6, bold: true, minScale: isFixed ? 1 : 0.5)
                .fixedSize(horizontal: false, vertical: isFixed)
            Capsule()
                .fill(Color(white: 0.1).opacity(0.45))
                .frame(width: 44, height: 2)
                .padding(.top, 12)
                .padding(.bottom, 12)
            serif(detail, size: 13, lines: 8, minScale: isFixed ? 1 : 0.6)
                .fixedSize(horizontal: false, vertical: isFixed)
        }
    }

    private func firstSentence(of section: ResultSection) -> AttributedString {
        let text = String(section.richText.characters)
        var sentence = text
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { found, _, _, stop in
            if let found { sentence = found.trimmingCharacters(in: .whitespacesAndNewlines) }
            stop = true
        }
        return AttributedString(sentence)
    }

    @ViewBuilder
    private func list(_ items: [ResultSection]) -> some View {
        if isLarge {
            VStack(spacing: 16) {
                ForEach(items.prefix(3), id: \.self) { item in
                    VStack(spacing: 2) {
                        serif(item.title ?? "", size: 17, lines: 1, bold: true)
                        if !item.details.isEmpty { caption(item.details, size: 10.5) }
                        if !item.text.isEmpty { serif(item.richText, size: 12, lines: 2).padding(.top, 1) }
                    }
                }
            }
        } else if isSmall {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items.prefix(2), id: \.self) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        serif(item.title ?? "", size: 13, lines: 2, bold: true, minScale: 0.75)
                        if let when = whenOrWhere(item) { caption(when, size: 9) }
                    }
                }
            }
        } else {
            VStack(spacing: 9) {
                ForEach(items.prefix(3), id: \.self) { item in
                    HStack(alignment: .firstTextBaseline) {
                        serif(item.title ?? "", size: 14.5, lines: 1, bold: true)
                        Spacer(minLength: 10)
                        if let when = whenOrWhere(item) {
                            caption(when, size: 10)
                                .layoutPriority(item.shortTime.isEmpty ? 0 : 1)
                        }
                    }
                }
            }
        }
    }

    private func whenOrWhere(_ item: ResultSection) -> String? {
        item.shortTime.isEmpty ? item.place : item.shortTime
    }

    private func serif(_ text: String, size: CGFloat, lines: Int, bold: Bool = false, minScale: CGFloat = 0.6) -> some View {
        // A word joiner keeps "40-word" from breaking across lines at the hyphen
        let unbroken = text.replacingOccurrences(of: "-", with: "-\u{2060}")
        return serif(AttributedString(unbroken), size: size, lines: lines, bold: bold, minScale: minScale)
    }

    private func serif(_ text: AttributedString, size: CGFloat, lines: Int, bold: Bool = false, minScale: CGFloat = 0.6) -> some View {
        Text(text)
            .font(.custom("Platypi", size: size).italic().weight(bold ? .bold : .regular))
            .foregroundStyle(Color(white: 0.1))
            .lineSpacing(-4)
            .lineLimit(lines)
            .minimumScaleFactor(minScale)
    }

    private func caption(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.custom("Lexend-Regular", size: size))
            .foregroundStyle(Color(white: 0.42))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

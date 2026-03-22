import SwiftUI
import Foundation
import UIKit

// MARK: - Markdown Text View

/// Renders AI output with proper markdown formatting:
/// `## Heading` lines appear slightly larger and semibold;
/// inline `**bold**` / `*italic*` render via AttributedString.
struct AppMarkdownText: View {
    let text: String
    let fontSize: CGFloat
    let color: Color
    /// When provided, body blocks containing [[N]] citation markers render as
    /// interactive UITextView; tapping [N] calls this closure with the number.
    var onCitationTap: ((Int) -> Void)? = nil

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, content: String)
        case body(id: Int, lines: String)

        var id: Int {
            switch self { case .heading(let i, _, _): return i; case .body(let i, _): return -i }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var pendingLines: [String] = []
        var blockID = 0

        func flush() {
            guard !pendingLines.isEmpty else { return }
            // Trim trailing blank lines
            var trimmed = pendingLines
            while trimmed.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { trimmed.removeLast() }
            if !trimmed.isEmpty {
                result.append(.body(id: blockID, lines: trimmed.joined(separator: "\n")))
                blockID += 1
            }
            pendingLines = []
        }

        for line in text.components(separatedBy: "\n") {
            let level = headingLevel(of: line)
            if level > 0 {
                flush()
                let content = line.trimmingCharacters(in: .whitespaces).dropFirst(level + 1)
                result.append(.heading(id: blockID, level: level, content: String(content)))
                blockID += 1
            } else {
                pendingLines.append(line)
            }
        }
        flush()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let content):
                    Text(stripCitationMarkers(content))
                        .font(Font.custom("Lexend", size: headingSize(level: level)).weight(.semibold))
                        .foregroundStyle(color)
                        .padding(.top, level <= 2 ? 8 : 4)
                        .padding(.bottom, 1)

                case .body(_, let lines):
                    bodyBlockView(lines)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func bodyBlockView(_ lines: String) -> some View {
        if let tap = onCitationTap, hasCitationMarkers(lines) {
            CitationBodyText(text: lines, fontSize: fontSize, color: color, onCitationTap: tap)
        } else {
            plainBodyText(stripCitationMarkers(lines))
        }
    }

    @ViewBuilder
    private func plainBodyText(_ text: String) -> some View {
        if let attr = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attr)
                .font(Font.custom("Lexend-Regular", size: fontSize))
                .foregroundStyle(color)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text)
                .font(Font.custom("Lexend-Regular", size: fontSize))
                .foregroundStyle(color)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headingSize(level: Int) -> CGFloat {
        switch level {
        case 1: return fontSize + 4
        case 2: return fontSize + 3
        case 3: return fontSize + 2
        default: return fontSize + 1
        }
    }
}

// MARK: - Citation Helpers

/// True if `text` contains any [[N]] citation markers.
func hasCitationMarkers(_ text: String) -> Bool {
    text.range(of: #"\[\[\d+\]\]"#, options: .regularExpression) != nil
}

/// Strips all [[N]] citation markers from `text`.
func stripCitationMarkers(_ text: String) -> String {
    text.replacingOccurrences(of: #"\[\[\d+\]\]"#, with: "", options: .regularExpression)
}

// MARK: - Citation Body Text

/// Renders a paragraph that may contain [[N]] citation markers as a non-scrolling
/// UITextView. Citation numbers appear as tappable superscript [N] in brand color;
/// tapping calls `onCitationTap` with the citation number.
struct CitationBodyText: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let color: Color
    let onCitationTap: (Int) -> Void

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.linkTextAttributes = [
            .foregroundColor: UIColor(Color.brand),
            .underlineStyle: NSNumber(value: 0)
        ]
        tv.delegate = context.coordinator
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        tv.attributedText = buildAttributedString()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? (uiView.bounds.width > 0 ? uiView.bounds.width : 375 - 44)
        let h = uiView.sizeThatFits(CGSize(width: w, height: .infinity)).height
        return CGSize(width: w, height: h)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CitationBodyText
        init(parent: CitationBodyText) { self.parent = parent }

        @available(iOS 17.0, *)
        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .link(let url) = textItem.content,
               url.scheme == "citation", let num = Int(url.host ?? "") {
                parent.onCitationTap(num)
                return nil
            }
            return defaultAction
        }

    }

    private func buildAttributedString() -> NSAttributedString {
        let baseFont = UIFont(name: "Lexend-Regular", size: fontSize) ?? .systemFont(ofSize: fontSize)
        let boldFont = UIFont(name: "Lexend-SemiBold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
        let italicFont = UIFont(name: "Lexend-Light", size: fontSize) ?? baseFont
        let uiColor = UIColor(color)
        let ps = NSMutableParagraphStyle()
        ps.lineSpacing = 4

        let result = NSMutableAttributedString()
        for part in _splitByCitations(text) {
            switch part {
            case .plain(let str):
                result.append(_makeBodySegment(str, regular: baseFont, bold: boldFont,
                                               italic: italicFont, color: uiColor, para: ps))
            case .citation(let num):
                let citeFont = UIFont(name: "Lexend-Regular", size: max(fontSize - 2, 8))
                    ?? .systemFont(ofSize: max(fontSize - 2, 8))
                result.append(NSAttributedString(string: "[\(num)]", attributes: [
                    .font: citeFont,
                    .foregroundColor: UIColor(Color.brand),
                    .link: URL(string: "citation://\(num)")!,
                    .baselineOffset: NSNumber(value: 2)
                ]))
            }
        }
        return result
    }
}

private enum _TextPart { case plain(String); case citation(Int) }

private func _splitByCitations(_ text: String) -> [_TextPart] {
    var parts: [_TextPart] = []
    var remaining = text
    guard let regex = try? NSRegularExpression(pattern: #"\[\[(\d+)\]\]"#) else {
        return [.plain(text)]
    }
    while !remaining.isEmpty {
        let ns = remaining as NSString
        guard let match = regex.firstMatch(in: remaining, range: NSRange(location: 0, length: ns.length)) else {
            parts.append(.plain(remaining)); break
        }
        if match.range.location > 0 { parts.append(.plain(ns.substring(to: match.range.location))) }
        if let num = Int(ns.substring(with: match.range(at: 1))) { parts.append(.citation(num)) }
        remaining = String(ns.substring(from: match.range.location + match.range.length))
    }
    return parts
}

private func _makeBodySegment(_ text: String, regular: UIFont, bold: UIFont,
                               italic: UIFont, color: UIColor, para: NSParagraphStyle) -> NSAttributedString {
    guard let attr = try? AttributedString(markdown: text,
                                           options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)),
          let ns = try? NSAttributedString(attr, including: \.uiKit) else {
        return NSAttributedString(string: text, attributes: [.font: regular, .foregroundColor: color, .paragraphStyle: para])
    }
    let mutable = NSMutableAttributedString(attributedString: ns)
    mutable.enumerateAttribute(.font, in: NSRange(location: 0, length: mutable.length)) { val, range, _ in
        let traits = (val as? UIFont)?.fontDescriptor.symbolicTraits ?? []
        let font: UIFont = traits.contains(.traitBold) ? bold : traits.contains(.traitItalic) ? italic : regular
        mutable.addAttribute(.font, value: font, range: range)
        mutable.addAttribute(.foregroundColor, value: color, range: range)
        mutable.addAttribute(.paragraphStyle, value: para, range: range)
    }
    return mutable
}

/// Returns the heading level (1-6) if `line` starts with `## `, else 0.
private func headingLevel(of line: String) -> Int {
    let t = line.trimmingCharacters(in: .whitespaces)
    var count = 0
    for ch in t {
        if ch == "#" { count += 1 } else { break }
    }
    guard count > 0, count <= 6, t.count > count,
          t[t.index(t.startIndex, offsetBy: count)] == " " else { return 0 }
    return count
}

/// Removes the leading title line from AI output.
/// A "title" is the first non-empty line if:
///   - it's followed immediately by a blank line
///   - it doesn't end with sentence-ending punctuation
///   - it doesn't look like a list item or heading
func stripLeadingTitle(_ text: String) -> String {
    var lines = text.components(separatedBy: "\n")
    guard let titleIdx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
        return text
    }
    let titleLine = lines[titleIdx].trimmingCharacters(in: .whitespaces)
    let nextIdx = titleIdx + 1
    let followedByBlank = nextIdx < lines.count && lines[nextIdx].trimmingCharacters(in: .whitespaces).isEmpty
    let looksLikeTitle = titleLine.count <= 120
        && !titleLine.hasPrefix("##")
        && !titleLine.hasPrefix("-")
        && !titleLine.hasPrefix("•")
        && !titleLine.hasSuffix(".")
        && !titleLine.hasSuffix("?")
        && !titleLine.hasSuffix("!")
    guard followedByBlank && looksLikeTitle else { return text }
    lines.removeSubrange(titleIdx...nextIdx)
    return lines.joined(separator: "\n")
}

// MARK: - AI Output Parsing

struct ParsedOutput {
    let body: String
    let sources: [Source]

    struct Source: Identifiable {
        let id = UUID()
        let title: String
        let url: URL
    }
}

/// Extracts `<a href="url">title</a>` links from AI output into a deduplicated
/// sources list, replacing each tag inline with its link text. Remaining HTML
/// entities and tags are also cleaned up.
func parseAIOutput(_ raw: String) -> ParsedOutput {
    let pattern = #"<a\s+href="([^"]+)"[^>]*>([^<]+)</a>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        return ParsedOutput(body: _stripHTMLTags(raw), sources: [])
    }

    let nsRaw = raw as NSString
    let fullRange = NSRange(location: 0, length: nsRaw.length)
    let matches = regex.matches(in: raw, range: fullRange)

    var sources: [ParsedOutput.Source] = []
    var seenURLs = Set<String>()
    for match in matches {
        let urlStr = nsRaw.substring(with: match.range(at: 1))
        let title = nsRaw.substring(with: match.range(at: 2))
        if let url = URL(string: urlStr), seenURLs.insert(urlStr).inserted {
            sources.append(ParsedOutput.Source(title: title, url: url))
        }
    }

    // Replace each <a> tag with its inner text, then strip remaining tags
    var body = regex.stringByReplacingMatches(in: raw, range: fullRange, withTemplate: "$2")
    body = _stripHTMLTags(body).trimmingCharacters(in: .whitespacesAndNewlines)

    return ParsedOutput(body: body, sources: sources)
}

private func _stripHTMLTags(_ text: String) -> String {
    var s = text
    s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: "&amp;", with: "&")
    s = s.replacingOccurrences(of: "&lt;", with: "<")
    s = s.replacingOccurrences(of: "&gt;", with: ">")
    s = s.replacingOccurrences(of: "&quot;", with: "\"")
    s = s.replacingOccurrences(of: "&#39;", with: "'")
    return s
}

// MARK: - Color

extension Color {
    static let brand = Color(hex: "#007BFF")
    static let brandGreen = Color(hex: "#DAFF01")
    static let brandRed = Color(hex: "#FF0B0C")

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch hex.count {
        case 6:
            (r, g, b, a) = (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (0, 0, 0, 255)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}

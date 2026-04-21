import SwiftUI
import Foundation

// MARK: - Markdown Text View

/// Renders AI output with proper markdown formatting:
/// `## Heading` lines appear slightly larger and semibold;
/// inline `**bold**` / `*italic*` render via AttributedString.
struct AppMarkdownText: View {
    let text: String
    let fontSize: CGFloat
    let color: Color
    var fontName: String = "Lexend"
    var italic: Bool = false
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
                    Text(content)
                        .font(Font.custom(fontName, size: headingSize(level: level)).weight(.semibold))
                        .foregroundStyle(color)
                        .padding(.top, level <= 2 ? 8 : 4)
                        .padding(.bottom, 1)

                case .body(_, let lines):
                    plainBodyText(lines)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func plainBodyText(_ text: String) -> some View {
        let baseFont: Font = italic
            ? Font.custom(fontName, size: fontSize).italic()
            : Font.custom(fontName, size: fontSize)
        if let attr = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attr)
                .font(baseFont)
                .foregroundStyle(color)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text)
                .font(baseFont)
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
    
    static let expOrange = Color(hex: "#FF8F1F")
    static let expYellow = Color(hex: "#FFC72C")
    static let expLime = Color(hex: "#A2D033")
    static let expGreen = Color(hex: "#00C875")
    static let expCyan = Color(hex: "#00BFC5")
    static let expBlue = Color(hex: "#4D92EB")
    static let expPurple = Color(hex: "#9747FF")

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

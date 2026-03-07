//
//  TextWidget.swift
//  proactivityWidget
//
//  UIViewRepresentable wrapping a UITextView with an NSTextContainer exclusion
//  zone for the decorative emoji, plus dynamic font sizing and markdown rendering.
//

import SwiftUI
import UIKit

struct TextWidget: UIViewRepresentable {
    let text: String
    let emojiRect: CGRect        // In the text view's own coordinate space (after padding)
    let containerSize: CGSize
    var minFontSize: CGFloat = 12
    var maxFontSize: CGFloat = 36

    func makeUIView(context: Context) -> UITextView {
        let textContainer = NSTextContainer(size: containerSize)
        textContainer.lineFragmentPadding = 0

        let layoutManager = NSLayoutManager()
        layoutManager.addTextContainer(textContainer)

        let storage = NSTextStorage()
        storage.addLayoutManager(layoutManager)

        let textView = UITextView(frame: .zero, textContainer: textContainer)
        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        // Update container size
        textView.textContainer.size = containerSize

        // Set the exclusion path (emoji bounding rect)
        if emojiRect != .zero {
            textView.textContainer.exclusionPaths = [UIBezierPath(rect: emojiRect)]
        } else {
            textView.textContainer.exclusionPaths = []
        }

        // Find largest font size that fits, then apply attributed string
        let fontSize = bestFitFontSize(for: text, in: textView)
        textView.attributedText = attributedString(for: text, fontSize: fontSize)
    }

    // MARK: - Dynamic font sizing

    private func bestFitFontSize(for text: String, in textView: UITextView) -> CGFloat {
        var low = minFontSize
        var high = maxFontSize
        var result = minFontSize

        // Binary search for the largest font size that fits
        while low <= high {
            let mid = (low + high) / 2
            let attributed = attributedString(for: text, fontSize: mid)
            if fits(attributed: attributed, in: textView) {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    private func fits(attributed: NSAttributedString, in textView: UITextView) -> Bool {
        let storage = NSTextStorage(attributedString: attributed)
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)

        let container = NSTextContainer(size: containerSize)
        container.lineFragmentPadding = 0
        if emojiRect != .zero {
            container.exclusionPaths = [UIBezierPath(rect: emojiRect)]
        }
        layoutManager.addTextContainer(container)

        // Force layout
        layoutManager.ensureLayout(for: container)
        let usedRect = layoutManager.usedRect(for: container)
        return usedRect.height <= containerSize.height && usedRect.width <= containerSize.width
    }

    // MARK: - Markdown → NSAttributedString

    private func lexendFont(size: CGFloat, weight: CGFloat = 400) -> UIFont {
        // Lexend-VariableFont_wght.ttf supports weights 100–900 via the 'wght' axis
        let baseFont = UIFont(name: "Lexend", size: size)
            ?? UIFont.systemFont(ofSize: size)
        let variationKey = UIFontDescriptor.AttributeName(rawValue: "NSCTFontVariationAttribute")
        let descriptor = baseFont.fontDescriptor.addingAttributes([
            variationKey: [2003265652: weight]   // 'wght' axis tag (0x77676874)
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    private func attributedString(for markdown: String, fontSize: CGFloat) -> NSAttributedString {
        let regularFont = lexendFont(size: fontSize, weight: 400)
        let boldFont = lexendFont(size: fontSize, weight: 700)
        let italicFont = UIFont(name: "Lexend-RegularItalic", size: fontSize)
            ?? UIFont.italicSystemFont(ofSize: fontSize)
        let boldItalicFont = UIFont(name: "Lexend-BoldItalic", size: fontSize)
            ?? UIFont.systemFont(ofSize: fontSize, weight: .bold)

        let result = NSMutableAttributedString()
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineHeightMultiple = 1.1

        // Parse inline markdown: **bold**, *italic*, ***bold+italic***
        let segments = parseMarkdownSegments(markdown)
        for segment in segments {
            let attrs: [NSAttributedString.Key: Any]
            switch segment.style {
            case .boldItalic:
                attrs = [
                    .font: boldItalicFont,
                    .foregroundColor: UIColor.black,
                    .paragraphStyle: paragraphStyle
                ]
            case .bold:
                attrs = [
                    .font: boldFont,
                    .foregroundColor: UIColor.black,
                    .paragraphStyle: paragraphStyle
                ]
            case .italic:
                attrs = [
                    .font: italicFont,
                    .foregroundColor: UIColor.black,
                    .paragraphStyle: paragraphStyle
                ]
            case .plain:
                attrs = [
                    .font: regularFont,
                    .foregroundColor: UIColor.black,
                    .paragraphStyle: paragraphStyle
                ]
            }
            result.append(NSAttributedString(string: segment.text, attributes: attrs))
        }

        return result
    }

    // MARK: - Inline markdown parser
    // Handles: **bold**, *italic*, ***bold+italic***

    private enum TextStyle { case plain, bold, italic, boldItalic }
    private struct Segment { let text: String; let style: TextStyle }

    private func parseMarkdownSegments(_ input: String) -> [Segment] {
        var segments: [Segment] = []
        var i = input.startIndex

        while i < input.endIndex {
            // Try ***bold+italic*** (check longest prefix first)
            if input[i...].hasPrefix("***"),
               let closeRange = input.range(of: "***", range: input.index(i, offsetBy: 3)..<input.endIndex) {
                let content = String(input[input.index(i, offsetBy: 3)..<closeRange.lowerBound])
                segments.append(Segment(text: content, style: .boldItalic))
                i = closeRange.upperBound
                continue
            }

            // Try **bold**
            if input[i...].hasPrefix("**"),
               let closeRange = input.range(of: "**", range: input.index(i, offsetBy: 2)..<input.endIndex) {
                let content = String(input[input.index(i, offsetBy: 2)..<closeRange.lowerBound])
                segments.append(Segment(text: content, style: .bold))
                i = closeRange.upperBound
                continue
            }

            // Try *italic*
            if input[i...].hasPrefix("*"),
               let closeRange = input.range(of: "*", range: input.index(i, offsetBy: 1)..<input.endIndex) {
                let content = String(input[input.index(i, offsetBy: 1)..<closeRange.lowerBound])
                segments.append(Segment(text: content, style: .italic))
                i = closeRange.upperBound
                continue
            }

            // Collect plain text up to next '*' (or end)
            var j = i
            while j < input.endIndex && input[j] != "*" {
                j = input.index(after: j)
            }
            if j > i {
                segments.append(Segment(text: String(input[i..<j]), style: .plain))
            }
            // If we landed on a '*' that didn't match, emit it literally and advance
            if j < input.endIndex && input[j] == "*" {
                segments.append(Segment(text: "*", style: .plain))
                j = input.index(after: j)
            }
            i = j
        }

        return segments
    }
}

//
//  FilledEmojiIcon.swift
//  proactivity
//

import SwiftUI
import CoreText

/// A NotoEmoji icon with a solid silhouette behind its lines, so whatever is
/// underneath doesn't show through the gaps in the outline.
struct FilledEmojiIcon: View {
    let emoji: String
    let color: Color
    /// Use the color of the surface the icon sits on.
    var fill: Color = Color(hex: "1a1a1a")
    /// How far the fill extends past the outline, as a thin separating edge.
    var edge: CGFloat = 2.5

    /// Follows the text size setting, the same way `.font(.custom(_:size:))` does.
    @ScaledMetric private var size: CGFloat

    init(emoji: String, size: CGFloat, color: Color) {
        self.emoji = emoji
        self.color = color
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        if let shape = EmojiShape.make(emoji: emoji, size: size) {
            // The lines and the fill are drawn from the same glyph, so they always line up.
            Canvas { context, _ in
                // The canvas is padded so the edge isn't clipped.
                context.translateBy(x: edge, y: edge + shape.ascent)
                let silhouette = Path(shape.silhouette)
                context.fill(silhouette, with: .color(fill))
                context.stroke(
                    silhouette,
                    with: .color(fill),
                    style: StrokeStyle(lineWidth: edge * 2, lineCap: .round, lineJoin: .round)
                )
                context.fill(Path(shape.outline), with: .color(color))
            }
            .frame(width: shape.width + edge * 2, height: shape.height + edge * 2)
            .padding(-edge)
            .accessibilityElement()
            .accessibilityLabel(emoji)
        } else {
            Text(emoji + "\u{FE0E}")
                .font(.custom("NotoEmoji-Regular", fixedSize: size))
                .fontWeight(.black)
                .foregroundStyle(color)
        }
    }
}

/// A NotoEmoji glyph's lines and its filled outer shape, with the baseline at y = 0 and y pointing down.
private final class EmojiShape {
    let outline: CGPath
    let silhouette: CGPath
    let width: CGFloat
    let ascent: CGFloat
    let height: CGFloat

    private init(outline: CGPath, silhouette: CGPath, width: CGFloat, ascent: CGFloat, height: CGFloat) {
        self.outline = outline
        self.silhouette = silhouette
        self.width = width
        self.ascent = ascent
        self.height = height
    }

    private static let cache = NSCache<NSString, EmojiShape>()

    /// Returns nil when the font has no glyph for the emoji, which leaves the icon unfilled.
    static func make(emoji: String, size: CGFloat) -> EmojiShape? {
        let key = "\(emoji)|\(size)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        // `.black` clamps to the font's heaviest weight (wght 700).
        let weightAxis = 0x77676874 // 'wght'
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontNameAttribute: "NotoEmoji-Regular",
            kCTFontVariationAttribute: [weightAxis: 700]
        ] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)

        let text = NSAttributedString(
            string: emoji + "\u{FE0E}",
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let line = CTLineCreateWithAttributedString(text)
        let outline = CGMutablePath()

        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName] else { continue }
            let runFont = value as! CTFont
            guard (CTFontCopyFamilyName(runFont) as String).hasPrefix("Noto Emoji") else { return nil }

            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let glyphPath = CTFontCreatePathForGlyph(runFont, glyph, nil) else { continue }
                outline.addPath(
                    glyphPath,
                    transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y)
                )
            }
        }
        guard !outline.isEmpty else { return nil }

        let result = EmojiShape(
            outline: outline,
            silhouette: fillingHoles(in: outline),
            width: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)),
            ascent: CTFontGetAscent(font),
            height: CTFontGetAscent(font) + CTFontGetDescent(font)
        )
        cache.setObject(result, forKey: key)
        return result
    }

    /// Keeps only the outer contour of each separate piece of the glyph.
    private static func fillingHoles(in path: CGPath) -> CGPath {
        let filled = CGMutablePath()
        for component in path.componentsSeparated(using: .winding) {
            var contours: [CGMutablePath] = []
            component.applyWithBlock { element in
                let p = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint:
                    let contour = CGMutablePath()
                    contour.move(to: p[0])
                    contours.append(contour)
                case .addLineToPoint: contours.last?.addLine(to: p[0])
                case .addQuadCurveToPoint: contours.last?.addQuadCurve(to: p[1], control: p[0])
                case .addCurveToPoint: contours.last?.addCurve(to: p[2], control1: p[0], control2: p[1])
                case .closeSubpath: contours.last?.closeSubpath()
                @unknown default: break
                }
            }
            let outer = contours.max {
                let a = $0.boundingBoxOfPath, b = $1.boundingBoxOfPath
                return a.width * a.height < b.width * b.height
            }
            if let outer { filled.addPath(outer) }
        }
        // Union the pieces so overlapping contours can't cancel each other out.
        return filled.normalized(using: .winding)
    }
}

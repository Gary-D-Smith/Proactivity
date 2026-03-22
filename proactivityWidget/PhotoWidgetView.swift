//
//  PhotoWidgetView.swift
//  proactivityWidget
//

import WidgetKit
import SwiftUI

// MARK: - Photo Widget View
//
// Design reference: Figma node 138-160 (photo-small)
// Layout (165×165 base):
//   Ghost card 1: center=(98.3, 61.45), 90.9×90.9, radius=10, #e6e6e6, rotate +3.16°
//   Ghost card 2: center=(62.07, 61.65), 90.9×90.9, radius=10, #e6e6e6, rotate -2.45°
//   Main photo:   center=(82.5, 61.5), 91×91, border=5pt #d9d9d9, radius=10
//   Name chip:    center=(83.5, 109),  81×16, radius=5, bg=#d9d9d9
//   Message text: center-x=83, top=124, width=124, 14pt, multiline

struct PhotoWidgetView: View {
    let flowHistory: FlowHistoryWidgetData
    let family: WidgetFamily

    private var cachedImage: UIImage? {
        guard let filename = flowHistory.imageCacheFilename,
              let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        return img
    }

    // Label shown in the chip — experienceTitle is always available
    private var chipLabel: String { flowHistory.mapPlaceName ?? flowHistory.experienceTitle }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 165.0  // scale factor

            ZStack(alignment: .topLeading) {

                // Ghost card — back (right, rotated clockwise)
                RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                    .fill(Color(white: 0.9))
                    .frame(width: 90.9 * s, height: 90.9 * s)
                    .rotationEffect(.degrees(3.16))
                    .position(x: 98.3 * s, y: 61.45 * s)

                // Ghost card — middle (left, rotated counter-clockwise)
                RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                    .fill(Color(white: 0.9))
                    .frame(width: 90.9 * s, height: 90.9 * s)
                    .rotationEffect(.degrees(-2.45))
                    .position(x: 62.07 * s, y: 61.65 * s)

                // Main photo — front
                ZStack {
                    if let img = cachedImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 91 * s, height: 91 * s)
                            .clipShape(RoundedRectangle(cornerRadius: 10 * s, style: .continuous))
                    } else {
                        // Placeholder when no image is cached
                        RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                            .fill(Color(white: 0.88))
                            .frame(width: 91 * s, height: 91 * s)
                        Text(flowHistory.experienceEmoji)
                            .font(.system(size: 32 * s))
                    }
                }
                .frame(width: 91 * s, height: 91 * s)
                .overlay(
                    RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                        .strokeBorder(Color(white: 0.85), lineWidth: 5 * s)
                )
                .position(x: 82.5 * s, y: 61.5 * s)

                // Name / label chip — overlaps bottom of photo
                ZStack {
                    RoundedRectangle(cornerRadius: 5 * s, style: .continuous)
                        .fill(Color(white: 0.85))
                    Text(chipLabel)
                        .font(.custom("Lexend-Regular", size: 12 * s))
                        .foregroundStyle(.black)
                        .lineLimit(1)
                }
                .frame(width: 81 * s, height: 16 * s)
                .clipped()
                .position(x: 83.5 * s, y: 109 * s)

                // Message text
                Text(flowHistory.outputMessage)
                    .font(.custom("Lexend-Regular", size: 14 * s))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(width: 124 * s)
                    .position(x: 83 * s, y: 138 * s)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

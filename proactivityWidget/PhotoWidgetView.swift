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

    private var displayTitle: String {
        if let t = flowHistory.imageTitle, !t.isEmpty { return t }
        if let p = flowHistory.mapPlaceName, !p.isEmpty { return p }
        return ""
    }

    private var displayCaption: String {
        if let c = flowHistory.shortCaption, !c.isEmpty { return c }
        let words = flowHistory.outputMessage
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .split(separator: " ")
        return words.prefix(6).joined(separator: " ") + (words.count > 6 ? "..." : "")
    }

    var body: some View {
        VStack(spacing: 0) {
            switch family {
            case .systemSmall:
                smallLayout
            case .systemMedium:
                mediumLayout
            case .systemLarge:
                largeLayout
            default:
                smallLayout
            }
        }
        .containerBackground(for: .widget) {
            Color.white
        }
    }

    private var smallLayout: some View {
        VStack(spacing: 0) {
            Spacer()
            
            ZStack(alignment: .bottom) {
                photoImage(width: 135, height: 95)
                
                if !displayTitle.isEmpty {
                    // Title chip
                    Text(displayTitle)
                        .font(.custom("Platypi", size: 8).italic().weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(white: 0.94))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .offset(y: 4)
                }
            }

            Spacer(minLength: 8)

            Text(displayCaption)
                .font(.custom("Lexend-Bold", size: 11))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 10)
            
            Spacer()
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            photoImage(width: 140, height: 100)
                .padding(.leading, 18)
            
            VStack(alignment: .leading, spacing: 4) {
                if !displayTitle.isEmpty {
                    Text(displayTitle)
                        .font(.custom("Platypi", size: 10).italic().weight(.medium))
                        .foregroundStyle(Color(white: 0.5))
                        .lineLimit(1)
                }
                
                Text(displayCaption)
                    .font(.custom("Lexend-Bold", size: 11))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
                    .lineLimit(5)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 12)
        }
    }

    private var largeLayout: some View {
        VStack(spacing: 0) {
            Spacer()
            
            ZStack(alignment: .bottom) {
                photoImage(width: 300, height: 210)
                
                if !displayTitle.isEmpty {
                    Text(displayTitle)
                        .font(.custom("Platypi", size: 12).italic().weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color(white: 0.94))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .offset(y: 6)
                }
            }

            Spacer(minLength: 20)

            Text(displayCaption)
                .font(.custom("Lexend-Bold", size: 20))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 24)
            
            Spacer()
        }
    }

    private func photoImage(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let img = cachedImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Color(white: 0.92)
                Text(flowHistory.experienceEmoji + "\u{FE0E}")
                    .font(.custom("NotoEmoji-Regular", size: 40))
                    .fontWeight(.black)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color(white: 0.94), lineWidth: 5)
        )
    }
}

//
//  MapPinWidgetView.swift
//  proactivityWidget
//

import WidgetKit
import SwiftUI
import MapKit

// MARK: - Map Pin Widget View
//
// Design reference: Figma node 138-178 (pin-small)
// Layout (165×165 base):
//   Map image:      left=16, top=13, width=136, height=90, border=5pt #d9d9d9, radius=15
//   Place chip:     left=27, top=96, width=116, height=19, radius=5, bg=#d9d9d9 (overlaps map bottom)
//   Message text:   centered at x=84, top=135.5, width=140, 15pt

struct MapPinWidgetView: View {
    let flowHistory: FlowHistoryWidgetData
    let family: WidgetFamily

    private var cachedImage: UIImage? {
        guard let filename = flowHistory.imageCacheFilename,
              let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        return img
    }

    private var displayTitle: String {
        if let p = flowHistory.mapPlaceName, !p.isEmpty { return p }
        if let t = flowHistory.imageTitle, !t.isEmpty { return t }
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
            Spacer(minLength: 6)

            ZStack(alignment: .bottom) {
                mapView(width: 140, height: 95)

                if !displayTitle.isEmpty {
                    Text(displayTitle)
                        .font(.custom("Platypi", size: 8).italic().weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(white: 0.94))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .offset(y: 8)
                }
            }

            Spacer(minLength: 10)

            Text(displayCaption)
                .font(.custom("Lexend-Bold", size: 9))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 6)

            Spacer(minLength: 6)
        }
    }

    private var mediumLayout: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer(minLength: 8)

                ZStack(alignment: .bottom) {
                    mapView(width: geo.size.width - 32, height: 100)
                        .padding(.horizontal, 16)

                    if !displayTitle.isEmpty {
                        Text(displayTitle)
                            .font(.custom("Platypi", size: 10).italic().weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Color(white: 0.94))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .offset(y: 10)
                    }
                }

                Spacer(minLength: 18)

                Text(displayCaption)
                    .font(.custom("Lexend-Bold", size: 11))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 24)

                Spacer(minLength: 8)
            }
        }
    }

    private var largeLayout: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack(alignment: .bottom) {
                mapView(width: 300, height: 210)
                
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

    private func mapView(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let img = cachedImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Color(white: 0.92)
                Image(systemName: "map.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.gray)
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

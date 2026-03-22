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

    // Cached static map snapshot (generated at experience-run time by MKMapSnapshotter)
    private var mapImage: UIImage? {
        guard let filename = flowHistory.imageCacheFilename,
              let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        return img
    }

    private var placeName: String { flowHistory.mapPlaceName ?? "" }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 165.0
            // Reserve space for 3 tagline lines + top spacing
            let taglineArea = 50 * s
            let mapH = geo.size.height - taglineArea - 4 * s  // 4pt top pad
            let hPad = 3 * s

            VStack(spacing: 0) {
                // ── Map image ──────────────────────────────────────────────
                ZStack {
                    if let img = mapImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width - hPad * 2, height: mapH)
                            .clipShape(RoundedRectangle(cornerRadius: 12 * s, style: .continuous))
                    } else if let lat = flowHistory.mapLatitude, let lon = flowHistory.mapLongitude {
                        let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                        Map(position: .constant(
                            .camera(MapCamera(centerCoordinate: coord, distance: 600, heading: 0, pitch: 0))
                        )) {
                            Marker("", coordinate: coord).tint(.red)
                        }
                        .disabled(true)
                        .frame(width: geo.size.width - hPad * 2, height: mapH)
                        .clipShape(RoundedRectangle(cornerRadius: 12 * s, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 12 * s, style: .continuous)
                            .fill(Color(white: 0.88))
                            .frame(width: geo.size.width - hPad * 2, height: mapH)
                    }

                    // Place name chip — anchored to bottom-left of map
                    if !placeName.isEmpty {
                        VStack {
                            Spacer()
                            HStack {
                                Text(placeName)
                                    .font(.custom("Platypi-LightItalic", size: 9 * s))
                                    .foregroundStyle(.black)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6 * s)
                                    .padding(.vertical, 3 * s)
                                    .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 4 * s, style: .continuous))
                                    .padding(.leading, 5 * s)
                                    .padding(.bottom, 5 * s)
                                Spacer()
                            }
                        }
                        .frame(width: geo.size.width - hPad * 2, height: mapH)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 12 * s, style: .continuous)
                        .strokeBorder(Color(white: 0.85), lineWidth: 3 * s)
                )
                .padding(.top, 4 * s)
                .padding(.horizontal, hPad)

                // ── Tagline ────────────────────────────────────────────────
                Text(flowHistory.outputMessage)
                    .font(.custom("Lexend-Regular", size: 10 * s))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 6 * s)
                    .padding(.top, 5 * s)

                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

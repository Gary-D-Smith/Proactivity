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
            let s = geo.size.width / 165.0  // scale factor

            ZStack(alignment: .topLeading) {

                // Map image
                ZStack {
                    if let img = mapImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 136 * s, height: 90 * s)
                            .clipShape(RoundedRectangle(cornerRadius: 15 * s, style: .continuous))
                    } else {
                        // Fallback: live Map view if no snapshot
                        if let lat = flowHistory.mapLatitude, let lon = flowHistory.mapLongitude {
                            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                            Map(position: .constant(
                                .camera(MapCamera(centerCoordinate: coord, distance: 600, heading: 0, pitch: 0))
                            )) {
                                Marker("", coordinate: coord).tint(.red)
                            }
                            .disabled(true)
                            .frame(width: 136 * s, height: 90 * s)
                            .clipShape(RoundedRectangle(cornerRadius: 15 * s, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 15 * s, style: .continuous)
                                .fill(Color(white: 0.88))
                                .frame(width: 136 * s, height: 90 * s)
                        }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 15 * s, style: .continuous)
                        .strokeBorder(Color(white: 0.85), lineWidth: 5 * s)
                )
                .position(x: (16 + 68) * s, y: (13 + 45) * s)

                // Place name chip — overlaps bottom edge of map
                if !placeName.isEmpty {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5 * s, style: .continuous)
                            .fill(Color(white: 0.85))
                        Text(placeName)
                            .font(.custom("Lexend-Regular", size: 12 * s))
                            .foregroundStyle(.black)
                            .lineLimit(1)
                    }
                    .frame(width: 116 * s, height: 19 * s)
                    .clipped()
                    .position(x: (27 + 58) * s, y: (96 + 9.5) * s)
                }

                // Message text — centered
                Text(flowHistory.outputMessage)
                    .font(.custom("Lexend-Regular", size: 15 * s))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(width: 140 * s)
                    .position(x: 84 * s, y: 136 * s)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

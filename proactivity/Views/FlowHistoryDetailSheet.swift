//
//  FlowHistoryDetailSheet.swift
//  proactivity
//

import SwiftUI
import UIKit
import MapKit

// MARK: - Flow History Detail Sheet

struct FlowHistoryDetailSheet: View {
    let flowHistory: FlowHistory
    let experience: Experience?

    @State private var showCopied = false
    @State private var highlightedSource: Int?

    // MARK: - Computed

    private enum DetectedOutput {
        case map(MapOutput)
        case photo(PhotoOutput)
        case basic(BasicOutput)
        case raw(String)
    }

    private var detectedOutput: DetectedOutput {
        if let mapOut = try? flowHistory.getOutputAsJSON(MapOutput.self), mapOut.latitude != 0 {
            return .map(mapOut)
        }
        if let photoOut = try? flowHistory.getOutputAsJSON(PhotoOutput.self), photoOut.style == "photo" {
            return .photo(photoOut)
        }
        if let basic = try? flowHistory.getOutputAsJSON(BasicOutput.self) {
            return .basic(basic)
        }
        return .raw(flowHistory.getOutputAsString() ?? "No output available")
    }

    private var rawMessage: String {
        switch detectedOutput {
        case .map(let o):   return o.message
        case .photo(let o): return o.message
        case .basic(let o):
            if let nested = try? JSONDecoder().decode(BasicOutput.self, from: o.message.data(using: .utf8) ?? Data()) {
                return nested.message
            }
            return o.message
        case .raw(let s):   return s
        }
    }

    private var parsedOutput: (richBody: String, shareBody: String, sources: [BasicOutput.Source]) {
        let richBody = prepareRichBody(rawMessage)
        let shareBody = parseAIOutput(plainClean(rawMessage)).body
        let sources: [BasicOutput.Source]
        switch detectedOutput {
        case .map(let o):   sources = o.sources ?? []
        case .photo(let o): sources = o.sources ?? []
        case .basic(let o): sources = o.sources ?? []
        case .raw:          sources = []
        }
        return (richBody: richBody, shareBody: shareBody, sources: sources)
    }

    /// Cached image for photo-type output, or the map snapshot for map-type output
    private var photoImage: UIImage? {
        switch detectedOutput {
        case .photo(let o):
            guard let filename = o.imageCacheFilename,
                  let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) else { return nil }
            return UIImage(contentsOfFile: url.path)
        case .map(let o):
            guard let filename = o.mapSnapshotFilename,
                  let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) else { return nil }
            return UIImage(contentsOfFile: url.path)
        default:
            return nil
        }
    }

    private var mapPlaceName: String? {
        if case .map(let o) = detectedOutput { return o.placeName }
        return nil
    }

    private func prepareRichBody(_ text: String) -> String {
        var s = stripLeadingTitle(text)
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func plainClean(_ text: String) -> String {
        var s = stripLeadingTitle(text)
        if let regex = try? NSRegularExpression(pattern: #"^#{1,6}\s+"#, options: .anchorsMatchLines) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        s = s.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<!\*)\*([^*]+)\*(?!\*)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var experienceEmoji: String {
        let img = experience?.img ?? ""
        return img.isEmpty ? "🧩" : img
    }

    private var chipLabel: String {
        experience?.title ?? flowHistory.title
    }

    private var formattedDate: String {
        let cal = Calendar.current
        let date = flowHistory.timeRun
        let formatter = DateFormatter()
        if cal.isDateInToday(date) {
            formatter.dateFormat = "'Today at' h:mm a"
        } else if cal.isDateInYesterday(date) {
            formatter.dateFormat = "'Yesterday at' h:mm a"
        } else {
            formatter.dateFormat = "MMM d 'at' h:mm a"
        }
        return formatter.string(from: date)
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 52)

                VStack(spacing: 0) {
                    // Drag handle
                    Capsule()
                        .fill(Color(hex: "444444"))
                        .frame(width: 36, height: 4)
                        .padding(.top, 12)
                        .padding(.bottom, 4)

                    // Header row — faux center gap lets content wrap around the floating emoji
                    HStack(alignment: .center, spacing: 0) {
                        Text(chipLabel)
                            .font(.custom("Lexend-Regular", size: 13))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(hex: "444444"), in: RoundedRectangle(cornerRadius: 6))

                        Spacer(minLength: 8)

                        // Reserved space for the floating emoji
                        Color.clear.frame(width: 96, height: 1)

                        Spacer(minLength: 8)

                        Text(formattedDate)
                            .font(.custom("Lexend-Regular", size: 10))
                            .foregroundStyle(Color(hex: "6d6d6d"))
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 20)

                    Rectangle()
                        .fill(Color(hex: "2e2e2e"))
                        .frame(height: 1)
                        .padding(.horizontal, 22)

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {

                                // Image preview — shown for both photo and map outputs
                                if let uiImage = photoImage {
                                    ZStack(alignment: .bottomLeading) {
                                        Image(uiImage: uiImage)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(height: 200)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                                        if let name = mapPlaceName {
                                            HStack(spacing: 5) {
                                                Image(systemName: "map.fill")
                                                    .font(.system(size: 10, weight: .medium))
                                                Text(name)
                                                    .font(.custom("Lexend-Regular", size: 12).weight(.semibold))
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                                            .padding(.horizontal, 12)
                                            .padding(.bottom, 10)
                                        }
                                    }
                                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .onTapGesture { openInMaps() }
                                    .padding(.horizontal, 22)
                                    .padding(.top, 20)
                                }

                                AppMarkdownText(
                                    text: parsedOutput.richBody,
                                    fontSize: 12,
                                    color: .white,
                                    onCitationTap: { num in
                                        withAnimation { proxy.scrollTo("hist-source-\(num)", anchor: .center) }
                                        highlightedSource = num
                                        Task {
                                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                                            highlightedSource = nil
                                        }
                                    }
                                )
                                .padding(.horizontal, 22)
                                .padding(.top, 28)
                                .padding(.bottom, parsedOutput.sources.isEmpty ? 28 : 16)

                                if !parsedOutput.sources.isEmpty {
                                    Rectangle()
                                        .fill(Color(hex: "333333"))
                                        .frame(height: 1)
                                        .padding(.horizontal, 22)

                                    Text("Sources")
                                        .font(.custom("Lexend-Regular", size: 11))
                                        .foregroundStyle(Color(hex: "6d6d6d"))
                                        .padding(.horizontal, 22)
                                        .padding(.top, 12)

                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(parsedOutput.sources.enumerated()), id: \.element.url) { idx, source in
                                            let sourceNum = idx + 1
                                            if let url = URL(string: source.url) {
                                                Link(destination: url) {
                                                    HStack(spacing: 5) {
                                                        Text("[\(sourceNum)]")
                                                            .font(.custom("Lexend-Regular", size: 10))
                                                            .foregroundStyle(Color.brand.opacity(0.7))
                                                        Image(systemName: "arrow.up.right.square")
                                                            .font(.system(size: 10, weight: .medium))
                                                        Text(source.title)
                                                            .font(.custom("Lexend-Regular", size: 12))
                                                            .lineLimit(1)
                                                    }
                                                    .foregroundStyle(Color.brand)
                                                }
                                                .padding(.vertical, 5)
                                                .padding(.horizontal, 8)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(highlightedSource == sourceNum
                                                              ? Color.brand.opacity(0.15) : Color.clear)
                                                )
                                                .animation(.easeInOut(duration: 0.35), value: highlightedSource)
                                                .id("hist-source-\(sourceNum)")
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.top, 6)
                                    .padding(.bottom, 28)
                                }
                            }
                        }
                        .scrollContentBackground(.hidden)
                    }

                    // Action bar
                    HStack(spacing: 10) {
                        Spacer()

                        Button(action: { copyOutput() }) {
                            HStack(spacing: 5) {
                                Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .medium))
                                Text(showCopied ? "Copied" : "Copy")
                                    .font(.custom("Lexend-Regular", size: 12))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(hex: "2a2a2a"))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color(hex: "3d3d3d"), lineWidth: 1.5)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .animation(.easeInOut(duration: 0.15), value: showCopied)

                        ShareLink(item: parsedOutput.shareBody) {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 11, weight: .medium))
                                Text("Share")
                                    .font(.custom("Lexend-Regular", size: 12))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(hex: "2a2a2a"))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color(hex: "3d3d3d"), lineWidth: 1.5)
                                    )
                            )
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: "1a1a1a"))
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: 28,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 28,
                    style: .continuous
                ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Floating emoji
            Text(experienceEmoji)
                .font(.system(size: 96))
                .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .bottom)
        .background(ClearHistorySheetBackground())
        .presentationBackground(Color.clear)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }

    // MARK: - Actions

    private func openInMaps() {
        guard case .map(let o) = detectedOutput else { return }
        let coord = CLLocationCoordinate2D(latitude: o.latitude, longitude: o.longitude)
        let item = MKMapItem(location: CLLocation(latitude: o.latitude, longitude: o.longitude), address: nil)
        item.name = o.placeName
        item.openInMaps(launchOptions: [MKLaunchOptionsMapCenterKey: NSValue(mkCoordinate: coord)])
    }

    private func copyOutput() {
        UIPasteboard.general.string = parsedOutput.shareBody
        showCopied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            showCopied = false
        }
    }
}

// MARK: - UIKit Background Clearer

private struct ClearHistorySheetBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            var v: UIView? = view
            for _ in 0..<6 {
                v = v?.superview
                v?.backgroundColor = .clear
            }
        }
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

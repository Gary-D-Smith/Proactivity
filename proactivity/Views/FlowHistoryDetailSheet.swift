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
    @State private var selectedZoomImage: IdentifiableImage? = nil

    struct IdentifiableImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    // MARK: - Computed

    private enum DetectedOutput {
        case map(MapOutput)
        case photo(PhotoOutput)
        case basic(BasicOutput)
        case raw(String)
    }

    private var detectedOutput: DetectedOutput {
        if let mapOut = try? flowHistory.getOutputAsJSON(MapOutput.self), !mapOut.placeName.isEmpty {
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
        var shareBody = parseAIOutput(plainClean(rawMessage)).body
        if case .map(let o) = detectedOutput, o.sections != nil {
            shareBody = [o.displayName, o.placeAddress, "\n" + shareBody].compactMap { $0 }.joined(separator: "\n")
        }
        let sources: [BasicOutput.Source]
        switch detectedOutput {
        case .map(let o):   sources = o.sources ?? []
        case .photo(let o): sources = o.sources ?? []
        case .basic(let o): sources = o.sources ?? []
        case .raw:          sources = []
        }
        return (richBody: richBody, shareBody: shareBody, sources: sources)
    }

    /// Cached photo for photo-type output, or Google Places photo for map-type output
    private var photoImage: UIImage? {
        switch detectedOutput {
        case .photo(let o):
            guard let filename = o.imageCacheFilename,
                  let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) else { return nil }
            return UIImage(contentsOfFile: url.path)
        case .map(let o):
            guard let filename = o.placePhotoFilename,
                  let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) else { return nil }
            return UIImage(contentsOfFile: url.path)
        default:
            return nil
        }
    }

    /// Apple Maps snapshot for map-type output (shown above the place photo)
    private var mapSnapshotImage: UIImage? {
        guard case .map(let o) = detectedOutput,
              let filename = o.mapSnapshotFilename,
              let url = WidgetDataService.shared.imageURLInAppGroup(filename: filename) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private var accentColor: Color {
        Color(hex: experience?.colorHex ?? "#FF8F1F")
    }

    /// Sections to lay out separately. Nil for older results and for a single
    /// piece of text such as a poem, which read better as one block.
    private var structuredSections: [ResultSection]? {
        let sections: [ResultSection]?
        switch detectedOutput {
        case .map(let o):   return o.sections
        case .photo(let o): sections = o.sections
        case .basic(let o): sections = o.sections
        case .raw:          sections = nil
        }
        guard let sections, sections.contains(where: { $0.kind != .text || $0.title != nil }) else { return nil }
        return sections
    }

    private var hasImageHeader: Bool {
        switch detectedOutput {
        case .map:   return true
        case .photo: return photoImage != nil
        default:     return false
        }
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
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(hex: "2a2a2a"))
                                    .shadow(color: Color(hex: experience?.colorHex ?? "#FF8F1F").opacity(0.4), radius: 6, x: 0, y: 0)
                            )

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

                                if case .map(let mapOut) = detectedOutput {
                                    placeHeader(mapOut)
                                        .padding(.horizontal, 22)
                                        .padding(.top, 18)
                                        .padding(.bottom, 16)
                                }

                                if case .photo(let photoOut) = detectedOutput, let uiImage = photoImage {
                                    VStack(alignment: .leading, spacing: 16) {
                                        zoomablePhoto(uiImage)
                                        // The result's own headline takes the title's place
                                        if let title = photoOut.imageTitle, !title.isEmpty,
                                           photoOut.sections?.contains(where: { $0.kind == .headline }) != true {
                                            ResultHeadline(text: title, size: 20, color: accentColor)
                                        }
                                    }
                                    .padding(.horizontal, 22)
                                    .padding(.top, 18)
                                    .padding(.bottom, 16)
                                }

                                if let sections = structuredSections {
                                    if hasImageHeader { ResultDivider().padding(.horizontal, 22) }
                                    ResultSectionsView(sections: sections, color: accentColor)
                                        .padding(.horizontal, 22)
                                        .padding(.bottom, parsedOutput.sources.isEmpty ? 12 : 0)
                                } else {
                                    AppMarkdownText(
                                        text: parsedOutput.richBody,
                                        fontSize: 12,
                                        color: .white,
                                        fontName: { if case .basic = detectedOutput { return "Platypi" }; return "Lexend" }(),
                                        italic: { if case .basic = detectedOutput { return true }; return false }()
                                    )
                                    .padding(.horizontal, 22)
                                    .padding(.top, hasImageHeader ? 4 : 28)
                                    .padding(.bottom, parsedOutput.sources.isEmpty ? 28 : 16)
                                }

                                if !parsedOutput.sources.isEmpty {
                                    Rectangle()
                                        .fill(.white.opacity(0.09))
                                        .frame(height: 1)
                                        .padding(.horizontal, 22)

                                    Text("Sources")
                                        .font(.custom("Lexend-Regular", size: 11))
                                        .foregroundStyle(Color(hex: "6d6d6d"))
                                        .padding(.horizontal, 22)
                                        .padding(.top, 12)

                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(parsedOutput.sources, id: \.url) { source in
                                            if let url = URL(string: source.url) {
                                                Link(destination: url) {
                                                    HStack(spacing: 5) {
                                                        Image(systemName: "arrow.up.right.square")
                                                            .font(.system(size: 10, weight: .medium))
                                                        Text(source.title)
                                                            .font(.custom("Lexend-Regular", size: 12))
                                                            .lineLimit(1)
                                                    }
                                                    .foregroundStyle(Color(hex: experience?.colorHex ?? "#007BFF"))
                                                }
                                                .padding(.vertical, 5)
                                                .padding(.horizontal, 8)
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
            FilledEmojiIcon(
                emoji: experienceEmoji,
                size: 72,
                color: Color(hex: experience?.colorHex ?? "#FF8F1F")
            )
            .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .bottom)
        .background(ClearHistorySheetBackground())
        .presentationBackground(Color.clear)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .fullScreenCover(item: $selectedZoomImage) { item in
            ZoomableImageOverlay(image: item.image) {
                selectedZoomImage = nil
            }
            .presentationBackground(.clear)
        }
    }

    // MARK: - Place & photo

    /// The place's photo with the map in its corner, or just the map if there is no photo
    private func placeHeader(_ mapOut: MapOutput) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let placePhoto = photoImage {
                zoomablePhoto(placePhoto)
                    .overlay(alignment: .bottomTrailing) {
                        if mapSnapshotImage != nil {
                            Button { openInMaps() } label: {
                                mapPreview(mapOut)
                                    .frame(width: 76, height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(Color(hex: "1a1a1a"), lineWidth: 3)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open in Maps")
                            .padding(10)
                        }
                    }
            } else {
                Button { openInMaps() } label: {
                    mapPreview(mapOut)
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open in Maps")
            }

            Button { openInMaps() } label: {
                VStack(alignment: .leading, spacing: 3) {
                    ResultHeadline(text: mapOut.displayName, size: 20, color: accentColor)
                    if !mapOut.addressLine.isEmpty { ResultDetailText(text: mapOut.addressLine) }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens in Maps")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func mapPreview(_ mapOut: MapOutput) -> some View {
        if let uiImage = mapSnapshotImage {
            Color.clear.overlay {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            }
        } else if let lat = mapOut.latitude, let lon = mapOut.longitude {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            Map(position: .constant(.region(MKCoordinateRegion(
                center: coord,
                latitudinalMeters: 600,
                longitudinalMeters: 600
            )))) {
                Marker(mapOut.placeName, coordinate: coord).tint(.red)
            }
            .allowsHitTesting(false)
        } else {
            Color(hex: "2a2a2a")
                .overlay {
                    Image(systemName: "map")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(Color(hex: "555555"))
                }
        }
    }

    private func zoomablePhoto(_ uiImage: UIImage) -> some View {
        Color.clear
            .frame(height: 200)
            .overlay {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture { selectedZoomImage = IdentifiableImage(image: uiImage) }
    }

    // MARK: - Actions

    private func openInMaps() {
        guard case .map(let o) = detectedOutput else { return }
        let query = o.placeName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        // Try Google Maps app first (with coordinates if available), fall back to browser
        let googleMapsAppUrl: URL? = {
            if let lat = o.latitude, let lon = o.longitude {
                return URL(string: "comgooglemaps://?q=\(query)&center=\(lat),\(lon)")
            }
            return URL(string: "comgooglemaps://?q=\(query)")
        }()
        if let appUrl = googleMapsAppUrl, UIApplication.shared.canOpenURL(appUrl) {
            UIApplication.shared.open(appUrl)
        } else if let webUrl = URL(string: "https://www.google.com/maps/search/?api=1&query=\(query)") {
            UIApplication.shared.open(webUrl)
        }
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

// MARK: - Zoomable Image Overlay

private struct ZoomableImageOverlay: View {
    let image: UIImage
    let onDismiss: () -> Void
    
    @State private var dragOffset: CGSize = .zero
    @State private var bgOpacity: Double = 0.4

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            
            Color.black
                .opacity(bgOpacity)
                .ignoresSafeArea()
            
            ZoomableScrollView {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
            .offset(y: dragOffset.height)
            .scaleEffect(1.0 - (abs(dragOffset.height) / 1000.0))
            .ignoresSafeArea()
            .gesture(
                DragGesture()
                    .onChanged { value in
                        dragOffset = value.translation
                        bgOpacity = max(0.1, 0.4 - (abs(value.translation.height) / 500.0))
                    }
                    .onEnded { value in
                        if abs(value.translation.height) > 100 {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                dragOffset.height = value.translation.height > 0 ? 1000 : -1000
                                bgOpacity = 0
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                onDismiss()
                            }
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                dragOffset = .zero
                                bgOpacity = 0.4
                            }
                        }
                    }
            )
            
            VStack {
                HStack {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(20)
                    .opacity(dragOffset == .zero ? 1 : 0)
                    Spacer()
                }
                Spacer()
            }
        }
    }
}

private struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    private var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = 5
        scrollView.minimumZoomScale = 1
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.clipsToBounds = false

        let hostingController = UIHostingController(rootView: content)
        hostingController.view.backgroundColor = .clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hostingController.view)

        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            hostingController.view.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            hostingController.view.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomableScrollView

        init(_ parent: ZoomableScrollView) {
            self.parent = parent
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return scrollView.subviews.first
        }
    }
}

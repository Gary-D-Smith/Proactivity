//
//  ExperienceDetailSheet.swift
//  proactivity
//

import SwiftUI
import SwiftData
import UIKit

// MARK: - ExperienceDetailSheet

struct ExperienceDetailSheet: View {
    let exp: Experience

    @Environment(UserService.self) private var userService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @Query private var allHistory: [FlowHistory]

    init(exp: Experience) {
        self.exp = exp
        let id = exp.experience_ID
        _allHistory = Query(
            filter: #Predicate<FlowHistory> { $0.experienceID == id },
            sort: \.timeRun,
            order: .reverse
        )
    }

    private var isEnabled: Bool {
        userService.isExperienceEnabled(exp.experience_ID)
    }

    private var scheduleLabel: String {
        guard let spec = try? JSONDecoder().decode(TriggerSpec.self, from: exp.triggerJSON) else {
            return "scheduled"
        }
        switch spec.type {
        case "button": return "on demand"
        case "interval":
            guard let mins = spec.intervalMinutes else { return "interval" }
            if mins == 1 { return "every minute" }
            if mins == 60 { return "every hour" }
            if mins > 60 && mins % 60 == 0 { return "every \(mins / 60) hours" }
            if mins >= 1440 { return "once a day" }
            return "every \(mins) min"
        case "time": return "every morning"
        case "weather": return "weather triggered"
        case "location_change": return "location triggered"
        default: return "scheduled"
        }
    }

    private var scheduleIcon: String {
        guard let spec = try? JSONDecoder().decode(TriggerSpec.self, from: exp.triggerJSON) else {
            return "clock"
        }
        switch spec.type {
        case "button": return "hand.tap"
        case "weather": return "cloud.rain"
        case "location_change": return "location"
        default: return "clock"
        }
    }

    /// Decoded and parsed from the most recent FlowHistory run.
    /// richBody keeps `## headings` and `**bold**` for rendering with AppMarkdownText.
    /// shareBody is fully plain text for sharing/copying.
    private var liveOutput: (richBody: String, shareBody: String, sources: [BasicOutput.Source])? {
        guard let history = allHistory.first else { return nil }
        let basic = try? history.getOutputAsJSON(BasicOutput.self)
        let rawMessage: String
        if let basic {
            if let nested = try? JSONDecoder().decode(BasicOutput.self, from: basic.message.data(using: .utf8) ?? Data()) {
                rawMessage = nested.message
            } else {
                rawMessage = basic.message
            }
        } else if let str = history.getOutputAsString() {
            rawMessage = str
        } else {
            return nil
        }
        let richBody = prepareRichBody(rawMessage)
        let shareBody = preparePlainBody(rawMessage)
        return (richBody: richBody, shareBody: shareBody, sources: basic?.sources ?? [])
    }

    /// Curated sample output shown before any live run
    private var exampleOutput: String? {
        guard let sample = exp.sampleOutput, !sample.isEmpty else { return nil }
        return sample
    }

    /// Strips HTML/cite tags and leading title; preserves `## headings` and `**bold**` for rendering.
    private func prepareRichBody(_ text: String) -> String {
        var s = stripLeadingTitle(text)
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Strips all markdown and HTML to plain readable text for sharing.
    private func preparePlainBody(_ text: String) -> String {
        return parseAIOutput(plainClean(text)).body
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

    var body: some View {
        ZStack(alignment: .top) {
            // Transparent gap at top + dark card below — keeps the card fill
            // from bleeding into the emoji zone
            VStack(spacing: 0) {
                Color.clear.frame(height: 52) // emoji center = 52pt from sheet top

                // Dark card starts here
                VStack(spacing: 0) {
                    dragHandle

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                // Space so content clears the hanging emoji bottom half
                                Color.clear.frame(height: 44)

                                // Title + Description + Pills
                                VStack(spacing: 0) {
                                    Text(exp.title)
                                        .font(.custom("Lexend-Regular", size: 28).weight(.medium))
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.center)
                                        .padding(.top, 10)

                                    Text(exp.descrip)
                                        .font(.custom("Lexend-Regular", size: 17))
                                        .italic()
                                        .foregroundStyle(Color(hex: "c0c0c0"))
                                        .multilineTextAlignment(.center)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.top, 14)

                                    schedulePill
                                        .padding(.top, 20)

                                    toggleRow
                                        .padding(.top, 20)
                                }
                                .padding(.horizontal, 40)

                                // Output Section
                                outputSection(proxy: proxy)
                                    .padding(.top, 48)
                                    .padding(.horizontal, 22)
                                    .padding(.bottom, 80)
                            }
                        }
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: "1a1a1a"))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 28, style: .continuous))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Emoji floats above the card's top edge
            Text((exp.img.isEmpty ? "🧩" : exp.img) + "\u{FE0E}")
                .font(.custom("NotoEmoji-Regular", size: 72))
                .fontWeight(.black)
                .foregroundStyle(Color(hex: exp.colorHex ?? "#FF8F1F"))
                .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .bottom)
        .background(ClearSheetBackground())
        .presentationBackground(Color.clear)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }

    // MARK: - Subviews

    private var dragHandle: some View {
        Color.clear.frame(height: 20)
    }

    private var schedulePill: some View {
        HStack(spacing: 6) {
            Image(systemName: scheduleIcon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
            Text(scheduleLabel)
                .font(.custom("Platypi-LightItalic", size: 12))
                .foregroundStyle(.white)
                .padding(.bottom, 3)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 5)
        .padding(.horizontal, 15)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color(hex: "2a2a2a"))
        )
        .overlay(
            Capsule()
                .stroke(Color(hex: exp.colorHex ?? "#FF8F1F").opacity(0.8), lineWidth: 1.5)
        )
    }

    private var toggleRow: some View {
        HStack(spacing: 20) {
            Toggle(
                "",
                isOn: Binding(
                    get: { isEnabled },
                    set: { _ in
                        Task {
                            await userService.toggleExperienceWithSync(
                                exp.experience_ID,
                                experience: exp,
                                firebaseService: firebaseService,
                                pushService: pushNotificationService
                            )
                        }
                    }
                )
            )
            .labelsHidden()
            .tint(Color(hex: exp.colorHex ?? "#FF8F1F"))
            .scaleEffect(1.2)
            .frame(width: 58) // account for scaled-up toggle hit area

            Text(isEnabled ? "enabled" : "disabled")
                .font(.custom("Lexend-Regular", size: 16))
                .italic()
                .foregroundStyle(Color(hex: "c0c0c0"))
        }
        .padding(.top, 4)
    }

    private func outputSection(proxy: ScrollViewProxy) -> some View {
        let parsed = liveOutput
        let fallbackText = exampleOutput
        let isExample = parsed == nil && fallbackText != nil
        let displayBody = parsed?.richBody ?? fallbackText
        let sources = parsed?.sources ?? []

        return ZStack(alignment: .topLeading) {
            // Dashed border box
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    Color(hex: "444444"),
                    style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                )
                .opacity(0.6)

            VStack(alignment: .leading, spacing: 0) {
                if let body = displayBody {
                    AppMarkdownText(
                        text: body,
                        fontSize: 14,
                        color: isExample ? Color(hex: "c0c0c0") : .white
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 32)
                    .padding(.bottom, sources.isEmpty ? 20 : 12)
                } else {
                    OutputSkeletonView()
                        .padding(.horizontal, 20)
                        .padding(.top, 32)
                        .padding(.bottom, 20)
                }

                // Sources — only shown for live output with web-search results
                if !sources.isEmpty {
                    Rectangle()
                        .fill(Color(hex: "333333"))
                        .frame(height: 1)
                        .padding(.horizontal, 20)

                    Text("Sources")
                        .font(.custom("Lexend-Regular", size: 11))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                        .padding(.horizontal, 20)
                        .padding(.top, 10)

                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(sources, id: \.url) { source in
                            if let url = URL(string: source.url) {
                                Link(destination: url) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.system(size: 10, weight: .medium))
                                        Text(source.title)
                                            .font(.custom("Lexend-Regular", size: 12))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(Color(hex: exp.colorHex ?? "#007BFF"))
                                }
                                .padding(.vertical, 5)
                                .padding(.horizontal, 8)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }

                // Share button row — only for live output
                if let shareText = parsed?.shareBody {
                    HStack {
                        Spacer()
                        ShareLink(item: shareText) {
                            Text("Share")
                                .font(.custom("Lexend-Regular", size: 11))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color(hex: "181818"))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(Color(hex: "434343"), lineWidth: 1.5)
                                        )
                                )
                        }
                        .padding(.trailing, 16)
                        .padding(.bottom, 14)
                    }
                } else {
                    Color.clear.frame(height: 14)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if isExample {
                Text("Sample")
                    .font(.custom("Lexend-Regular", size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(hex: "2a2a2a"))
                            .shadow(color: Color(hex: exp.colorHex ?? "#FF8F1F").opacity(0.4), radius: 6, x: 0, y: 0)
                    )
                    .offset(x: 16, y: -14)
            }
        }
        .padding(.top, 14)
    }
}

// MARK: - UIKit Sheet Background Clearer

/// Traverses the UIKit view hierarchy to clear the sheet container's background,
/// which `.presentationBackground(Color.clear)` alone doesn't fully do.
private struct ClearSheetBackground: UIViewRepresentable {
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

// MARK: - Output Skeleton

private struct OutputSkeletonView: View {
    @State private var opacity: Double = 0.2

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(hex: "d9d9d9").opacity(opacity))
                    .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16)
            }
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(hex: "d9d9d9").opacity(opacity))
                .frame(width: 140, height: 16)
        }
        .frame(minHeight: 100)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                opacity = 0.4
            }
        }
    }
}

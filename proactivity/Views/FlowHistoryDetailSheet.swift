//
//  FlowHistoryDetailSheet.swift
//  proactivity
//

import SwiftUI
import UIKit

// MARK: - Flow History Detail Sheet

struct FlowHistoryDetailSheet: View {
    let flowHistory: FlowHistory
    let experience: Experience?

    @State private var showCopied = false

    // MARK: - Computed

    private var outputMessage: String {
        guard let outputString = flowHistory.getOutputAsString() else {
            return "No output available"
        }
        if let basic = try? flowHistory.getOutputAsJSON(BasicOutput.self) {
            let raw = basic.message
            if let nested = try? JSONDecoder().decode(BasicOutput.self, from: raw.data(using: .utf8) ?? Data()) {
                return cleanMarkdown(nested.message)
            }
            return cleanMarkdown(raw)
        }
        return cleanMarkdown(outputString)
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

    private func cleanMarkdown(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<!\*)\*([^*]+)\*(?!\*)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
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

                    ScrollView {
                        Text(outputMessage)
                            .font(.custom("Lexend-Regular", size: 12))
                            .foregroundStyle(.white)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 28)
                    }
                    .scrollContentBackground(.hidden)

                    // Action bar
                    HStack(spacing: 10) {
                        Spacer()

                        Button(action: copyOutput) {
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

                        ShareLink(item: outputMessage) {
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

    private func copyOutput() {
        UIPasteboard.general.string = outputMessage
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

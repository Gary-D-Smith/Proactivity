//
//  ResultSectionsView.swift
//  proactivity
//
//  The body of a result, split into headline, events, message to send, and notes.
//

import SwiftUI
import UIKit

struct ResultSectionsView: View {
    let sections: [ResultSection]
    let color: Color

    private var hasHeadline: Bool { sections.contains { $0.kind == .headline } }
    /// Lists of events keep their text lined up, even next to an event with no date
    private var showsDateSquares: Bool {
        sections.contains { $0.kind == .item && ($0.day != nil || $0.time != nil) }
    }
    /// A headline with only plain text under it gets extra room
    private var isStatement: Bool {
        sections.allSatisfy { $0.kind == .headline || ($0.kind == .text && $0.title == nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                if index > 0 { ResultDivider() }
                row(section)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
            }
        }
    }

    @ViewBuilder
    private func row(_ section: ResultSection) -> some View {
        switch section.kind {
        case .headline:
            ResultHeadline(text: section.text, size: isStatement ? 26 : 20, color: color)

        case .item:
            HStack(alignment: .top, spacing: 14) {
                if showsDateSquares { DateSquare(day: section.day) }
                VStack(alignment: .leading, spacing: 3) {
                    ResultHeadline(text: section.title ?? "", size: 15, color: color)
                    if !section.details.isEmpty { ResultDetailText(text: section.details) }
                    if !section.text.isEmpty { grayText(section).padding(.top, 1) }
                }
            }

        case .copy:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    label(section.title ?? "Try sending")
                    Spacer(minLength: 8)
                    CopyMessageButton(text: section.text, color: color)
                }
                serifText(section)
            }

        case .text where section.title == nil && hasHeadline:
            grayText(section)

        case .text:
            VStack(alignment: .leading, spacing: 3) {
                if let title = section.title { label(title) }
                serifText(section)
            }

        case .note:
            VStack(alignment: .leading, spacing: 3) {
                if let title = section.title { label(title) }
                Text(section.richText)
                    .font(.custom("Lexend-Regular", size: 11))
                    .foregroundStyle(Color(hex: "8a8a8a"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.custom("Lexend-Regular", size: 10.5))
            .foregroundStyle(Color(hex: "8a8a8a"))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func serifText(_ section: ResultSection) -> some View {
        Text(section.richText)
            .font(.custom("Platypi", size: 12).italic())
            .foregroundStyle(.white)
            .lineSpacing(-2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func grayText(_ section: ResultSection) -> some View {
        Text(section.richText)
            .font(.custom("Lexend-Regular", size: 11))
            .foregroundStyle(Color(hex: "b4b4b4"))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The one element on a result that carries the experience's color
struct ResultHeadline: View {
    let text: String
    let size: CGFloat
    let color: Color

    var body: some View {
        Text(text)
            .font(.custom("Platypi", size: size).italic().weight(.semibold))
            .foregroundStyle(color)
            .lineSpacing(-2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// An event's time and venue, or a place's address
struct ResultDetailText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.custom("Lexend-Regular", size: 10.5))
            .foregroundStyle(Color(hex: "e6e6e6"))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ResultDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.09))
            .frame(height: 1)
    }
}

/// The event's date, or a repeat icon when it isn't on one particular day
private struct DateSquare: View {
    let day: Date?
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 44

    var body: some View {
        let side = min(scaledSide, 75)
        Group {
            if let day {
                VStack(spacing: -side * 0.03) {
                    Text(day.formatted(.dateTime.month(.abbreviated)).uppercased())
                        .font(.custom("Lexend-Regular", fixedSize: side * 0.2).weight(.medium))
                        .foregroundStyle(Color(hex: "9a9a9a"))
                    Text(day.formatted(.dateTime.day()))
                        .font(.custom("Lexend-Regular", fixedSize: side * 0.42).weight(.semibold))
                        .foregroundStyle(.white)
                }
            } else {
                Image(systemName: "repeat")
                    .font(.system(size: side * 0.4, weight: .medium))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: side, height: side)
        .background(
            RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                .fill(.white.opacity(0.06))
        )
        .accessibilityElement(children: .combine)
    }
}

private struct CopyMessageButton: View {
    let text: String
    let color: Color
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                copied = false
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                Text(copied ? "Copied" : "Copy message")
                    .font(.custom("Lexend-Regular", size: 12).weight(.medium))
            }
            .foregroundStyle(color)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: copied)
    }
}

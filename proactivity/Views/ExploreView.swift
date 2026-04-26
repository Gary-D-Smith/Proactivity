//
//  ExploreView.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftUI
import SwiftData

// MARK: - ExploreView

struct ExploreView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(UserService.self) private var userService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @Query(sort: \Experience.title, order: .forward) private var experiences: [Experience]
    @State private var selectedExperience: Experience?

    var body: some View {
        ZStack(alignment: .top) {
            // Parallax background — only covers the hero zone
            parallaxBackground
                .frame(height: 600)
                .ignoresSafeArea(edges: .top)

            // Fixed header — sits above the scroll, doesn't move
            headerSection
                .allowsHitTesting(false)

            // Scrollable content
            ScrollView {
                // Spacer to clear the fixed header
                Color.clear.frame(height: 200)

                // Divider + cards flush together
                VStack(spacing: 0) {
                    dividerSection
                    cardsSection
                }
            }
            .refreshable {
                try? await firebaseService?.fetchAndApplyExperiences()
            }
            .tint(.white)
        }
        .background(Color(hex: "212121"))
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selectedExperience) { exp in
            ExperienceDetailSheet(exp: exp)
                .environment(userService)
                .environment(\.firebaseService, firebaseService)
                .environment(\.pushNotificationService, pushNotificationService)
        }
    }

    // MARK: - Parallax Background

    @ViewBuilder
    private var parallaxBackground: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color(hex: "0a0a0a")

                // White glow — upper center
                Ellipse()
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 300, height: 300)
                    .blur(radius: 70)
                    .position(
                        x: geo.size.width * 0.55,
                        y: 180
                    )

                // Red shape — top left, partially off screen
                Image("shape-2")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 130)
                    .foregroundStyle(Color.brandRed)
                    .position(
                        x: -10,
                        y: 130
                    )

                // Blue shape — top right, partially off screen
                Image("shape-3")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 70)
                    .foregroundStyle(Color.brand)
                    .position(
                        x: geo.size.width - 70,
                        y: -10
                    )

                // Yellow-green shape — left of center
                Image("shape-1")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 100)
                    .foregroundStyle(Color.brandGreen)
                    .rotationEffect(.degrees(-5))
                    .position(
                        x: geo.size.width - 80,
                        y: 240
                    )


            }
            .clipped()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: -10) {
            Text("Explore")
                .font(.custom("Lexend-Regular", size: 38).weight(.medium))
                .foregroundStyle(.white)
                .tracking(2)
            Text("experiences")
                .font(.custom("Platypi-LightItalic", size: 28))
                .foregroundStyle(Color(hex: "6d6d6d"))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.bottom, 52)
    }

    // MARK: - Divider

    private var dividerSection: some View {
        Image("section-divider")
            .resizable()
            .scaledToFill()
            .frame(height: 80)
            .clipped()
    }

    // MARK: - Cards

    private static let categoryOrder: [(key: String?, label: String, emoji: String)] = [
        ("touch_grass",      "Touch Grass",      "🌿"),
        ("creative_hustle",  "Creative Hustle",  "🎨"),
        ("locked_in",        "Locked In",        "🔒"),
        ("gym_rat",          "Gym Rat",          "💪"),
        ("side_quest",       "Side Quest",       "🗺️"),
        (nil,                "Other",            "🧩")
    ]

    private func colorForCategory(_ cat: String?) -> String {
        switch cat {
        case "touch_grass": return "#A2D033" // Lime
        case "creative_hustle": return "#9747FF" // Purple
        case "locked_in": return "#4D92EB" // Blue
        case "gym_rat": return "#FF8F1F" // Orange
        case "side_quest": return "#00BFC5" // Cyan
        default: return "#00C875" // Green
        }
    }

    private var cardsSection: some View {
        LazyVStack(spacing: 0) {
            if userService.isPaused {
                HStack(spacing: 10) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                    Text("All experiences paused — resume in Profile")
                        .font(.custom("Lexend-Regular", size: 13))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                    Spacer()
                }
                .padding(.horizontal, 34)
                .padding(.top, 20)
                .padding(.bottom, 4)
            }

            if experiences.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No experiences found")
                        .font(.custom("Lexend-Regular", size: 16))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 60)
                .frame(maxWidth: .infinity)
            } else {
                ForEach(Array(Self.categoryOrder.enumerated()), id: \.element.label) { idx, section in
                    let filtered = experiences.filter { $0.category == section.key }
                    if !filtered.isEmpty {
                        // Section header
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .clear, location: 0.0),
                                            .init(color: Color(hex: colorForCategory(section.key)).opacity(0.85), location: 1.0)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1)
                            Text(section.label.uppercased())
                                .font(.custom("Lexend-Regular", size: 12).weight(.semibold))
                                .foregroundStyle(Color(hex: colorForCategory(section.key)))
                                .tracking(2)
                                .fixedSize()
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: Color(hex: colorForCategory(section.key)).opacity(0.5), location: 0.0),
                                            .init(color: .clear, location: 1.0)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1)
                        }
                        .padding(.horizontal, 34)
                        .padding(.top, idx == 0 ? 10 : 28)
                        .padding(.bottom, 4)

                        ForEach(filtered) { exp in
                            ExploreCard(exp: exp, onTap: { selectedExperience = exp })
                                .environment(userService)
                        }
                    }
                }
            }
        }
        .padding(.top, 0)
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity)
        .background(Color(hex: "212121"))
    }
}

// MARK: - ExploreCard

private struct ExploreCard: View {
    let exp: Experience
    let onTap: () -> Void
    @Environment(UserService.self) private var userService
    @Environment(ProcessingStateService.self) private var processingStateService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.pushNotificationService) private var pushNotificationService

    private var isEnabled: Bool {
        userService.isExperienceEnabled(exp.experience_ID)
    }

    private var isPaused: Bool {
        userService.isPaused
    }

    private var categoryColor: Color {
        Color(hex: exp.colorHex ?? "#FF8F1F")
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // Card rectangle — shifted right so the icon overlaps the left edge
            HStack(spacing: 0) {
                // Reserve space for the portion of the icon that sits inside the card
                Color.clear.frame(width: 52)

                // Title + description
                VStack(alignment: .leading, spacing: 4) {
                    Text(exp.title)
                        .font(.custom("Lexend-Regular", size: 17))
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(exp.descrip)
                        .font(.custom("Lexend-Regular", size: 13))
                        .foregroundStyle(Color(hex: "9a9a9a"))
                        .lineSpacing(2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Chevron
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .padding(.leading, 12)
                    .padding(.trailing, 12)
            }
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(Color(hex: "373737"))
            )
            .padding(.leading, 40) // card starts here, icon overlaps from left

            // Icon circle — sits to the left, half overlapping the card
            ZStack {
                Circle()
                    .fill(Color(hex: "303030"))
                    .frame(width: 76, height: 76)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [categoryColor.opacity(0.10), categoryColor.opacity(0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: 38
                        )
                    )
                    .blendMode(.plusLighter)
                    .frame(width: 76, height: 76)
                Text((exp.img.isEmpty ? "🧩" : exp.img) + "\u{FE0E}")
                    .font(.custom("NotoEmoji-Regular", size: 32))
                    .foregroundStyle(categoryColor)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                Circle()
                    .fill(Color(hex: "181818"))
                    .frame(width: 40, height: 40)
                Image(systemName: isEnabled ? (isPaused ? "pause.circle.fill" : "checkmark.circle.fill") : "plus.circle")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(isEnabled ? (isPaused ? Color(hex: "6d6d6d") : Color(hex: exp.colorHex ?? "#FF8F1F")) : Color.white.opacity(0.35))
                    .contentTransition(.symbolEffect(.replace))
            }
            .offset(x: 18, y: 12)
            .onTapGesture {
                let wasEnabled = userService.isExperienceEnabled(exp.experience_ID)
                let localProcessingService = processingStateService
                let localFirebase = firebaseService
                let localUser = userService
                let localPush = pushNotificationService
                
                if !wasEnabled {
                    localProcessingService.markAsLoading(exp.experience_ID.uuidString)
                }
                
                Task.detached { @MainActor in
                    if !wasEnabled {
                        defer { localProcessingService.clearProcessingState(exp.experience_ID.uuidString) }
                        await localUser.toggleExperienceWithSync(
                            exp.experience_ID,
                            experience: exp,
                            firebaseService: localFirebase,
                            pushService: localPush
                        )
                        // Push notification will trigger fetchLatestResults — no need to call it here too
                    } else {
                        await localUser.toggleExperienceWithSync(
                            exp.experience_ID,
                            experience: exp,
                            firebaseService: localFirebase,
                            pushService: localPush
                        )
                    }
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 36)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .accessibilityLabel(isEnabled ? "Disable \(exp.title)" : "Enable \(exp.title)")
    }
}

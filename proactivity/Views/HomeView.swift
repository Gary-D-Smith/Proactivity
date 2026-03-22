//
//  HomeView.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData
import CoreLocation

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(UserService.self) private var userService
    @Environment(FlowHistoryService.self) private var flowHistoryService
    @Environment(AnthropicService.self) private var anthropicService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.processingStateService) private var processingStateService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @Query private var experiences: [Experience]
    @Query(sort: \FlowHistory.timeRun, order: .reverse) private var flowHistory: [FlowHistory]
    @State private var runningExperienceID: UUID?
    @State private var isRefreshing = false
    @State private var selectedFlowHistory: FlowHistory?
    @State private var selectedExperience: Experience?

    var enabledExperiences: [Experience] {
        experiences.filter { userService.isExperienceEnabled($0.experience_ID) }
    }

    var userFlowHistory: [FlowHistory] {
        guard let userID = userService.currentUser?.userID else { return [] }
        return flowHistory.filter { $0.userID == userID }
    }

    // MARK: - Time-based

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning,"
        case 12..<17: return "Good Afternoon,"
        case 17..<21: return "Good Evening,"
        default: return "Good Night,"
        }
    }

    private var userName: String {
        userService.currentUser?.firstName ?? "Era"
    }

    private var activityEmoji: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<6:   return "😴"
        case 6..<8:   return "☕️"
        case 8..<10:  return "🍳"
        case 10..<12: return "💼"
        case 12..<14: return "🥗"
        case 14..<17: return "💻"
        case 17..<19: return "🥤"
        case 19..<22: return "🎉"
        default:      return "😴"
        }
    }

    private var timeOfDayEmoji: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "☀️"
        case 12..<17: return "🌤️"
        case 17..<21: return "🌇"
        default:     return "🌙"
        }
    }

    private var wildcardAnimalEmoji: String {
        let animals = ["🐶", "🐱", "🦊", "🐻", "🐼", "🐨", "🦁", "🐯", "🦉", "🦄", "🐸", "🦋", "🐢", "🦜", "🐧", "🦩"]
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return animals[day % animals.count]
    }

    var body: some View {
        ZStack(alignment: .top) {
            parallaxBackground
                .frame(height: 600)
                .ignoresSafeArea(edges: .top)

            headerSection

            ScrollView {
                Color.clear.frame(height: 200)
                VStack(spacing: 0) {
                    dividerSection
                    cardsSection
                }
            }
            .refreshable {
                await fetchFirebaseResults()
            }
            .tint(.white)
        }
        .background(Color(hex: "212121"))
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selectedFlowHistory) { history in
            FlowHistoryDetailSheet(
                flowHistory: history,
                experience: experiences.first { $0.experience_ID == history.experienceID }
            )
        }
        .sheet(item: $selectedExperience) { exp in
            ExperienceDetailSheet(exp: exp)
        }
    }

    // MARK: - Parallax Background

    @ViewBuilder
    private var parallaxBackground: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color(hex: "0a0a0a")

                // White glow
                Ellipse()
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 300, height: 300)
                    .blur(radius: 70)
                    .position(x: geo.size.width * 0.55, y: 180)

                // Big activity emoji — top left, partially off screen (mirrors shape-2)
                Text(activityEmoji)
                    .font(.system(size: 120))
                    .position(x: -5, y: 130)

                // Small time-of-day emoji — top right, partially off screen (mirrors shape-3)
                Text(timeOfDayEmoji)
                    .font(.system(size: 80))
                    .rotationEffect(.degrees(8))
                    .position(x: geo.size.width - 80, y: -5)

                // Medium wildcard animal — right side, lower (mirrors shape-1)
                Text(wildcardAnimalEmoji)
                    .font(.system(size: 90))
                    .rotationEffect(.degrees(20))
                    .position(x: geo.size.width - 80, y: 225)
            }
            .clipped()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: -6) {
            Text(greeting)
                .font(.custom("Platypi-LightItalic", size: 24))
                .foregroundStyle(Color(hex: "6d6d6d"))
            Text(userName)
                .font(.custom("Lexend-Regular", size: 38).weight(.medium))
                .foregroundStyle(.white)
                .tracking(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.bottom, 32)
    }

    // MARK: - Divider

    private var dividerSection: some View {
        ZStack {
            Image("section-divider")
                .resizable()
                .scaledToFill()
                .frame(height: 80)
                .clipped()

            ProgressView()
                .scaleEffect(1.25)
                .tint(Color(hex: "6d6d6d"))
                .opacity(isRefreshing ? 1 : 0)
                .scaleEffect(isRefreshing ? 1 : 0.4)
                .animation(.spring(response: 0.4, dampingFraction: 0.6), value: isRefreshing)
        }
    }

    // MARK: - Cards Section

    private var cardsSection: some View {
        LazyVStack(spacing: 0) {
            quickRunSection
            pastFlowsSection
        }
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity)
        .background(Color(hex: "212121"))
    }

    // MARK: - Quick Run Section

    private var quickRunSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if enabledExperiences.isEmpty {
                Text("Enable experiences in Explore to run them here")
                    .font(.custom("Lexend-Regular", size: 14))
                    .foregroundStyle(Color(hex: "6d6d6d"))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(enabledExperiences, id: \.experience_ID) { exp in
                            HomeRunButton(experience: exp, runningExperienceID: $runningExperienceID) {
                                selectedExperience = exp
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                }
            }
        }
        .padding(.top, 0)
        .padding(.bottom, 16)
        .animation(.easeInOut(duration: 0.3), value: runningExperienceID)
    }

    // MARK: - Past Flows Section

    private var pastFlowsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !userFlowHistory.isEmpty {
                HStack {
                    Spacer()
                    Button(action: { clearFlowHistory() }) {
                        Text("Clear")
                            .font(.custom("Lexend-Regular", size: 13))
                            .foregroundStyle(Color(hex: "6d6d6d"))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
            }

            LazyVStack(spacing: 24) {
                if runningExperienceID != nil {
                    FlowHistorySkeleton()
                        .padding(.horizontal, 22)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }

                if userFlowHistory.isEmpty && runningExperienceID == nil {
                    Text("No flows yet — run an experience to get started")
                        .font(.custom("Lexend-Regular", size: 14))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 20)
                } else {
                    ForEach(userFlowHistory, id: \.historyID) { history in
                        Button { selectedFlowHistory = history } label: {
                            FlowHistoryCard(
                                flowHistory: history,
                                experience: experiences.first { $0.experience_ID == history.experienceID }
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 22)
                        .transition(.opacity)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.3), value: runningExperienceID)
            .animation(.easeInOut(duration: 0.3), value: userFlowHistory.count)
        }
        .padding(.top, 8)
    }

    // MARK: - Actions

    private func fetchFirebaseResults() async {
        guard let firebase = firebaseService else { return }
        isRefreshing = true
        defer {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                isRefreshing = false
            }
        }
        do {
            let results = try await firebase.fetchLatestResults()
            print("Fetched \(results.count) results from Firebase")
        } catch {
            print("Error fetching Firebase results: \(error)")
        }
    }

    private func clearFlowHistory() {
        guard let userID = userService.currentUser?.userID else { return }
        flowHistoryService.deleteAllHistoryForUser(userID)
    }
}

// MARK: - Home Run Button (compact horizontal-scroll card)

private struct HomeRunButton: View {
    let experience: Experience
    @Binding var runningExperienceID: UUID?
    var onCardTap: () -> Void
    @Environment(AnthropicService.self) private var anthropicService
    @Environment(FlowHistoryService.self) private var flowHistoryService
    @Environment(UserService.self) private var userService
    @Environment(\.locationService) private var locationService

    private var isRunning: Bool { runningExperienceID == experience.experience_ID }

    var body: some View {
        VStack(spacing: 0) {
            Text(experience.img.isEmpty ? "🧩" : experience.img)
                .font(.system(size: 24))
                .padding(.top, 12)

            Text(experience.title)
                .font(.custom("Lexend-Regular", size: 14).weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .tracking(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.top, 8)

            Spacer(minLength: 8)

            Button(action: {
                guard !isRunning else { return }
                runningExperienceID = experience.experience_ID
                Task { await runExperience() }
            }) {
                ZStack {
                    if isRunning {
                        ProgressView()
                            .scaleEffect(0.7)
                            .tint(.white)
                    } else {
                        Text("Run")
                            .font(.custom("Lexend-Regular", size: 14).weight(.semibold))
                            .foregroundStyle(.white)
                            .tracking(0.7)
                    }
                }
                .frame(width: 48, height: 22)
                .background(Color(hex: "404040"), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isRunning)
            .padding(.bottom, 12)
        }
        .frame(width: 130)
        .frame(minHeight: 118, maxHeight: .infinity)
        .background(Color(hex: "4b4b4b"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { onCardTap() }
    }

    private func runExperience() async {
        defer { Task { @MainActor in runningExperienceID = nil } }
        do {
            struct FlowSpec: Codable { let prompt: String; let needsWebSearch: Bool? }
            guard let flowSpec = try? JSONDecoder().decode(FlowSpec.self, from: experience.flowJSON) else { return }

            // Build context system prompt (time always; location if available)
            var contextLines = ["Current time: \(DateFormatter.localizedString(from: .now, dateStyle: .full, timeStyle: .short))"]
            if let loc = locationService?.lastLocation {
                // Include raw coordinates + reverse-geocoded city name so web search works well
                contextLines.append("User coordinates: \(loc.coordinate.latitude), \(loc.coordinate.longitude)")
            }
            let systemPrompt = contextLines.joined(separator: "\n")

            let useWebSearch = flowSpec.needsWebSearch == true
            let response = try await anthropicService.createChatCompletion(
                prompt: flowSpec.prompt,
                systemPrompt: systemPrompt,
                useWebSearch: useWebSearch
            )
            let basicOutput: BasicOutput
            if let data = response.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(BasicOutput.self, from: data) {
                basicOutput = parsed
            } else {
                basicOutput = BasicOutput(style: "basic", emoji: nil, message: response)
            }
            let outputData = try JSONEncoder().encode(basicOutput)
            guard let userID = userService.currentUser?.userID else { return }
            _ = flowHistoryService.createHistoryEntry(
                experienceID: experience.experience_ID,
                userID: userID,
                title: experience.title,
                outputData: outputData
            )
            try? await Task.sleep(nanoseconds: 300_000_000)
        } catch {
            print("HomeRunButton: failed to run experience: \(error)")
        }
    }
}

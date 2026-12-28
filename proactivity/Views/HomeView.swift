//
//  HomeView.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

// MARK: - Sheet

private enum HomeSheet: Identifiable {
    case flowHistory(FlowHistory)
    case experience(Experience)

    var id: String {
        switch self {
        case .flowHistory(let h): return "history-\(h.historyID)"
        case .experience(let e): return "experience-\(e.experience_ID)"
        }
    }
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AuthService.self) private var authService
    @Environment(UserService.self) private var userService
    @Environment(FlowHistoryService.self) private var flowHistoryService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(ProcessingStateService.self) private var processingStateService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @Query private var experiences: [Experience]
    @Query(sort: \FlowHistory.timeRun, order: .reverse) private var flowHistory: [FlowHistory]
    @State private var isRefreshing = false
    @State private var activeSheet: HomeSheet?
    /// Ordered list of experience IDs currently occupying a loading slot in the feed.
    @State private var loadingSlotIDs: [UUID] = []
    /// Maps experience ID → the FlowHistory that just arrived, used to cross-fade card over skeleton.
    @State private var fadingInCards: [UUID: FlowHistory] = [:]
    @State private var lastRefreshDate = Date()
    @State private var runErrorMessage: String?
    @Binding var deepLinkFlowHistoryID: UUID?

    init(deepLinkFlowHistoryID: Binding<UUID?> = .constant(nil)) {
        _deepLinkFlowHistoryID = deepLinkFlowHistoryID
    }

    var enabledExperiences: [Experience] {
        experiences.filter { userService.isExperienceEnabled($0.experience_ID) }
    }

    /// IDs of all experiences currently running — combines direct run button taps
    /// and server-side processing state so multiple concurrent runs are tracked.
    private var processingExperienceIDs: Set<UUID> {
        var ids = Set<UUID>()
        for exp in enabledExperiences {
            if processingStateService.processingStates[exp.experience_ID.uuidString]?.state == .processing {
                ids.insert(exp.experience_ID)
            }
        }
        return ids
    }

    private func startProcessingListeners() {
        // Results are stored under the Firebase sign-in ID, not the local user ID
        guard let userId = authService.currentFirebaseUID else { return }
        for exp in enabledExperiences {
            processingStateService.listenToExperienceState(userId: userId, experienceId: exp.experience_ID.uuidString)
        }
    }

    var userFlowHistory: [FlowHistory] {
        guard let userID = userService.currentUser?.userID else { return [] }
        return flowHistory.filter { $0.userID == userID }
    }

    /// History items not currently being shown inside a loading slot (to avoid duplication).
    private var regularFlowHistory: [FlowHistory] {
        let fadingHistoryIDs = Set(fadingInCards.values.map(\.historyID))
        return userFlowHistory.filter { !fadingHistoryIDs.contains($0.historyID) }
    }

    /// Adds any currently-processing experience IDs to the loading slot list
    /// and ensures any stuck slots from missed updates are cleared.
    private func syncLoadingSlotsFromProcessing() {
        for id in processingExperienceIDs where !loadingSlotIDs.contains(id) {
            loadingSlotIDs.insert(id, at: 0)
        }
        
        let staleIDs = loadingSlotIDs.filter { !processingExperienceIDs.contains($0) }
        for id in staleIDs {
            // Trigger cleanup for slots that stopped processing while we were away
            triggerFadeIn(for: id)
        }
    }

    // MARK: - Time-based

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning,"
        case 12..<17: return "Good Afternoon,"
        case 17..<21: return "Good Evening,"
        default: return "Good Evening,"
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
        GeometryReader { geo in
            ZStack(alignment: .top) {
                parallaxBackground
                    .frame(height: 600)
                    .ignoresSafeArea(edges: .top)

                headerSection

                ScrollView {
                    Color.clear.frame(height: 200)
                    VStack(spacing: 0) {
                        dividerSection
                        cardsSection(minHeight: max(geo.size.height - 280, 0))
                    }
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    await fetchFirebaseResults()
                }
                .tint(.white)
            }
        }
        .background(Color(hex: "212121"))
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .flowHistory(let history):
                FlowHistoryDetailSheet(
                    flowHistory: history,
                    experience: experiences.first { $0.experience_ID == history.experienceID }
                )
            case .experience(let exp):
                ExperienceDetailSheet(exp: exp)
            }
        }
        .alert(
            "Couldn't run that experience",
            isPresented: Binding(
                get: { runErrorMessage != nil },
                set: { if !$0 { runErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(runErrorMessage ?? "")
        }
        .onAppear {
            startProcessingListeners()
            syncLoadingSlotsFromProcessing()
        }
        .onChange(of: enabledExperiences.count) { startProcessingListeners() }
        .onChange(of: authService.currentFirebaseUID) { startProcessingListeners() }
        .onChange(of: processingExperienceIDs) { oldIDs, newIDs in
            // Add newly processing experiences as slots
            let added = newIDs.subtracting(oldIDs)
            for id in added where !loadingSlotIDs.contains(id) {
                loadingSlotIDs.insert(id, at: 0)
            }
            // When an experience stops processing, trigger fade-in for its slot
            let removed = oldIDs.subtracting(newIDs)
            for id in removed where loadingSlotIDs.contains(id) {
                triggerFadeIn(for: id)
                Task { await finishLoadingSlot(for: id) }
            }
        }
        .onChange(of: userFlowHistory) { oldHistory, newHistory in
            // Fallback: catch new history items whose slot is still active
            let oldIDs = Set(oldHistory.map(\.historyID))
            for item in newHistory where !oldIDs.contains(item.historyID) {
                guard loadingSlotIDs.contains(item.experienceID),
                      fadingInCards[item.experienceID] == nil else { continue }
                triggerFadeIn(for: item.experienceID)
            }
        }
        .onChange(of: deepLinkFlowHistoryID) { _, newID in
            guard let id = newID,
                  let history = flowHistory.first(where: { $0.historyID == id }) else { return }
            activeSheet = .flowHistory(history)
            deepLinkFlowHistoryID = nil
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

    private func cardsSection(minHeight: CGFloat) -> some View {
        LazyVStack(spacing: 0) {
            quickRunSection
            pastFlowsSection
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        .padding(.bottom, 48)
        .background(Color(hex: "212121"))
    }

    // MARK: - Quick Run Section

    private var quickRunSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if userService.isPaused {
                HStack(spacing: 12) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Experiences paused")
                            .font(.custom("Lexend-Regular", size: 14).weight(.medium))
                            .foregroundStyle(Color(hex: "c0c0c0"))
                        Text("Resume in Profile")
                            .font(.custom("Lexend-Regular", size: 12))
                            .foregroundStyle(Color(hex: "6d6d6d"))
                    }
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 20)
            } else if enabledExperiences.isEmpty {
                Text("Enable experiences in Explore to run them here")
                    .font(.custom("Lexend-Regular", size: 14))
                    .foregroundStyle(Color(hex: "6d6d6d"))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(enabledExperiences, id: \.experience_ID) { exp in
                            HomeRunButton(
                                experience: exp,
                                isRunning: processingStateService.processingStates[exp.experience_ID.uuidString]?.state == .processing,
                                onRun: {
                                    let localProcessingService = processingStateService
                                    let localFirebase = firebaseService
                                    
                                    localProcessingService.markAsLoading(exp.experience_ID.uuidString)
                                    Task.detached { @MainActor in
                                        defer { localProcessingService.clearProcessingState(exp.experience_ID.uuidString) }
                                        do {
                                            guard let fb = localFirebase else { return }
                                            try await fb.runExperienceNow(experienceId: exp.experience_ID.uuidString)
                                            // Push notification will trigger fetchLatestResults — no need to call it here too
                                        } catch {
                                            print("[HomeView] Run failed: \(error)")
                                            runErrorMessage = error.localizedDescription
                                        }
                                    }
                                },
                                onCardTap: {
                                    activeSheet = .experience(exp)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                }
            }
        }
        .padding(.top, 0)
        .padding(.bottom, 16)
        .animation(.easeInOut(duration: 0.4), value: processingExperienceIDs.count)
        .animation(.easeInOut(duration: 0.3), value: userService.isPaused)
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
                // One slot per loading experience — shows skeleton until result arrives,
                // then cross-fades the completed card in at the same position.
                ForEach(loadingSlotIDs, id: \.self) { expID in
                    ZStack {
                        FlowHistorySkeleton(experience: experiences.first { $0.experience_ID == expID })
                            .opacity(fadingInCards[expID] == nil ? 1 : 0)
                            .animation(.easeInOut(duration: 0.35), value: fadingInCards[expID] == nil)

                        if let history = fadingInCards[expID] {
                            Button { activeSheet = .flowHistory(history) } label: {
                                FlowHistoryCard(
                                    flowHistory: history,
                                    experience: experiences.first { $0.experience_ID == expID },
                                    refreshTrigger: lastRefreshDate
                                )
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 22)
                    .animation(.easeInOut(duration: 0.35), value: fadingInCards[expID] != nil)
                }

                if regularFlowHistory.isEmpty && loadingSlotIDs.isEmpty {
                    Text("No flows yet — run an experience to get started")
                        .font(.custom("Lexend-Regular", size: 14))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 20)
                } else {
                    ForEach(regularFlowHistory, id: \.historyID) { history in
                        Button { activeSheet = .flowHistory(history) } label: {
                            FlowHistoryCard(
                                flowHistory: history,
                                experience: experiences.first { $0.experience_ID == history.experienceID },
                                refreshTrigger: lastRefreshDate
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 22)
                        .transition(.opacity)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.4), value: loadingSlotIDs.count)
            .animation(.easeInOut(duration: 0.4), value: regularFlowHistory.count)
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
        async let experienceSync: () = { try? await firebase.fetchAndApplyExperiences() }()
        do {
            let results = try await firebase.fetchLatestResults()
            print("Fetched \(results.count) results from Firebase")
            lastRefreshDate = Date()
        } catch {
            print("Error fetching Firebase results: \(error)")
        }
        _ = await experienceSync
    }

    private func clearFlowHistory() {
        guard let userID = userService.currentUser?.userID else { return }
        flowHistoryService.deleteAllHistoryForUser(userID)
    }

    /// Fetches the result of a run that just ended, then clears its slot even if
    /// the run failed, so the skeleton never stays on screen.
    private func finishLoadingSlot(for experienceID: UUID) async {
        _ = try? await firebaseService?.fetchLatestResults()
        triggerFadeIn(for: experienceID)
        guard fadingInCards[experienceID] == nil,
              !processingExperienceIDs.contains(experienceID) else { return }
        withAnimation { loadingSlotIDs.removeAll { $0 == experienceID } }
    }

    private func triggerFadeIn(for experienceID: UUID) {
        // Fallback or early return: if we already triggered fade for this ID, skip
        guard fadingInCards[experienceID] == nil else { return }
        
        // Grab the most recent flow history for this experience ID
        guard let history = userFlowHistory.first(where: { $0.experienceID == experienceID }) else {
            // No history found at all, just clear the loading slot if it's no longer processing
            if !processingExperienceIDs.contains(experienceID) {
                if let idx = loadingSlotIDs.firstIndex(of: experienceID) {
                    loadingSlotIDs.remove(at: idx)
                }
            }
            return
        }

        // Only trigger the cross-fade if this history record is "fresh" (e.g. within last 60 seconds).
        // If it's old, the user hasn't received the new result yet, so we keep the skeleton.
        let isFresh = abs(history.timeRun.timeIntervalSinceNow) < 60
        guard isFresh else { return }

        fadingInCards[experienceID] = history
        
        // Remove from slot list after user has a moment to see the card
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            // Cleanup state
            if let idx = loadingSlotIDs.firstIndex(of: experienceID) {
                withAnimation {
                    _ = loadingSlotIDs.remove(at: idx)
                }
            }
            fadingInCards[experienceID] = nil
        }
    }
}

// MARK: - Home Run Button (compact horizontal-scroll card)

private struct HomeRunButton: View {
    let experience: Experience
    let isRunning: Bool
    var onRun: () -> Void
    var onCardTap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text((experience.img.isEmpty ? "🧩" : experience.img) + "\u{FE0E}")
                .font(.custom("NotoEmoji-Regular", size: 24))
                .fontWeight(.black)
                .foregroundStyle(Color(hex: experience.colorHex ?? "#FF8F1F"))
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
                onRun()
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
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: "2a2a2a"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: Color(hex: experience.colorHex ?? "#444444").opacity(0.8), location: 0.0),
                            .init(color: Color(hex: experience.colorHex ?? "#444444").opacity(0.3), location: 0.2),
                            .init(color: .clear, location: 0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.8, y: 0.8)
                    ),
                    lineWidth: 1.0
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { onCardTap() }
    }

}

// MARK: - Previews

//
//  HomeView.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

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
    @State private var isFetchingResults = false

    // Filter experiences to only those with button triggers and enabled for the user
    var buttonExperiences: [Experience] {
        experiences.filter { experience in
            guard let triggerData = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
                return false
            }
            return triggerData.type == "button" && userService.isExperienceEnabled(experience.experience_ID)
        }
    }

    // Filter experiences to interval/scheduled triggers (show all, enabled or not)
    var scheduledExperiences: [Experience] {
        experiences.filter { experience in
            guard let triggerData = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
                return false
            }
            return triggerData.type == "interval"
        }
    }

    // Get flow history for current user
    var userFlowHistory: [FlowHistory] {
        guard let userID = userService.currentUser?.userID else { return [] }
        return flowHistory.filter { $0.userID == userID }
    }
    
    var body: some View {
        NavigationStack { 
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Button-triggered experiences section
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Experiences")
                                .font(.title2)
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        
                        if buttonExperiences.isEmpty {
                            Text("No experiences available")
                                .foregroundStyle(.secondary)
                                .font(.body)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 32)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(buttonExperiences, id: \.experience_ID) { experience in
                                    ExperienceButtonWrapper(
                                        experience: experience,
                                        runningExperienceID: $runningExperienceID
                                    )
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 32)

                    // Scheduled Experiences section
                    if !scheduledExperiences.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Scheduled Experiences")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            LazyVStack(spacing: 12) {
                                ForEach(scheduledExperiences, id: \.experience_ID) { experience in
                                    ScheduledExperienceCard(
                                        experience: experience,
                                        processingInfo: processingStateService?.getProcessingInfo(for: experience.experience_ID.uuidString),
                                        isEnabled: userService.isExperienceEnabled(experience.experience_ID),
                                        onToggle: {
                                            Task {
                                                await userService.toggleExperienceWithSync(
                                                    experience.experience_ID,
                                                    experience: experience,
                                                    firebaseService: firebaseService,
                                                    pushService: pushNotificationService
                                                )
                                            }
                                        },
                                        onRunNow: {
                                            Task {
                                                guard userService.isExperienceEnabled(experience.experience_ID) else {
                                                    return
                                                }
                                                do {
                                                    try await firebaseService?.runExperienceNow(
                                                        experienceId: experience.experience_ID.uuidString
                                                    )
                                                } catch {
                                                    print("Error running scheduled experience now: \(error)")
                                                }
                                            }
                                        }
                                    )
                                    .padding(.horizontal, 16)
                                    .onAppear {
                                        // Start listening to processing state when card appears
                                        if let userId = userService.currentUser?.userID.uuidString {
                                            processingStateService?.listenToExperienceState(
                                                userId: userId,
                                                experienceId: experience.experience_ID.uuidString
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 32)
                    }

                    // Past Flows section (always show for refresh button)
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Past Flows")
                                .font(.title2)
                                .fontWeight(.semibold)
                            Spacer()

                            Button(action: {
                                Task { await fetchFirebaseResults() }
                            }) {
                                if isFetchingResults {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(isFetchingResults)

                            if !userFlowHistory.isEmpty {
                                Button(action: {
                                    clearFlowHistory()
                                }) {
                                    Text("Clear")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                            
                            LazyVStack(spacing: 12) {
                                // Show loading skeleton if running
                                if runningExperienceID != nil {
                                    FlowHistorySkeleton()
                                        .padding(.horizontal, 16)
                                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                                }
                                
                                // Show completed flows
                                ForEach(userFlowHistory, id: \.historyID) { history in
                                    FlowHistoryCard(
                                        flowHistory: history,
                                        experience: experiences.first { $0.experience_ID == history.experienceID }
                                    )
                                    .padding(.horizontal, 16)
                                    .transition(.opacity)
                                }
                            }
                        .animation(.easeInOut(duration: 0.3), value: runningExperienceID)
                        .animation(.easeInOut(duration: 0.3), value: userFlowHistory.count)
                    }
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("Home")
        }
    }

    private func fetchFirebaseResults() async {
        guard let firebase = firebaseService else {
            print("FirebaseService not available")
            return
        }

        isFetchingResults = true
        defer { isFetchingResults = false }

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

#Preview {
    HomeView()
        .modelContainer(for: [Experience.self], inMemory: true)
}

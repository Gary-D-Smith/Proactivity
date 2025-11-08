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
    @Query private var experiences: [Experience]
    @Query(sort: \FlowHistory.timeRun, order: .reverse) private var flowHistory: [FlowHistory]
    @State private var runningExperienceID: UUID?
    
    // Filter experiences to only those with button triggers and enabled for the user
    var buttonExperiences: [Experience] {
        experiences.filter { experience in
            guard let triggerData = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
                return false
            }
            return triggerData.type == "button" && userService.isExperienceEnabled(experience.experience_ID)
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
                    
                    // Past Flows section
                    if !userFlowHistory.isEmpty || runningExperienceID != nil {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Past Flows")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                Spacer()
                                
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
            }
            .navigationTitle("Home")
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


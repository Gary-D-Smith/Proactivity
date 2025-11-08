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
    @Query private var experiences: [Experience]
    
    // Filter experiences to only those with button triggers and enabled for the user
    var buttonExperiences: [Experience] {
        experiences.filter { experience in
            guard let triggerData = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
                return false
            }
            return triggerData.type == "button" && userService.isExperienceEnabled(experience.experience_ID)
        }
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
                                    ExperienceButton(experience: experience)
                                        .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                    .padding(.top, 16)
                }
            }
            .navigationTitle("Home")
        }
    }
}

#Preview {
    HomeView()
        .modelContainer(for: [Experience.self], inMemory: true)
}


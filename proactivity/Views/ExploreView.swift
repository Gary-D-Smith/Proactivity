//
//  ExploreView.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftUI
import SwiftData

struct ExploreView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(UserService.self) private var userService
    @Query(sort: \Experience.title, order: .forward) private var experiences: [Experience]

    var body: some View {
        ScrollView {
            if experiences.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text("No experiences found")
                        .font(.headline)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                    ForEach(experiences) { exp in
                        ExperienceCard(exp: exp)
                            .environment(userService)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("Explore")
//        .toolbar {
//            ToolbarItem(placement: .navigationBarTrailing) {
//                Button {
//                    Task { @MainActor in
//                        seedDefaultsIfEmpty(modelContext)
//                        
//                        // Sync the experiences with the user service
//                        userService.syncWithExperiences(experiences)
//                        
//                        // Force a small delay to let SwiftData update the query
//                        try? await Task.sleep(for: .milliseconds(100))
//                        print("🐛 After seeding - experience count: \(experiences.count)")
//                    }
//                } label: {
//                    Image(systemName: "arrow.clockwise.circle")
//                }
//                .help("Reseed defaults (no-op if already present)")
//            }
//        }
    }
}

private struct ExperienceCard: View {
    let exp: Experience
    @Environment(\.modelContext) private var modelContext
    @Environment(UserService.self) private var userService
    
    private var isEnabled: Bool {
        userService.isExperienceEnabled(exp.experience_ID)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Icon with light grey background circle
            Text(exp.img.isEmpty ? "🧩" : exp.img)
                .font(.system(size: 28))
                .frame(width: 48, height: 48)
                .background(
                    Circle()
                        .fill(Color(.systemGray5))
                )
                .accessibilityHidden(true)

            // Title, description, and toggle
            VStack(alignment: .leading, spacing: 8) {
                Text(exp.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(exp.descrip)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                
                // Enable/Disable Toggle
                HStack {
                    Text(isEnabled ? "Enabled" : "Disabled")
                        .font(.caption)
                        .foregroundStyle(isEnabled ? .green : .secondary)
                    
                    Toggle("", isOn: Binding(
                        get: { isEnabled },
                        set: { _ in
                            userService.toggleExperience(exp.experience_ID)
                        }
                    ))
                    .toggleStyle(SwitchToggleStyle(tint: .black))
                    .accessibilityLabel(isEnabled ? "Disable \(exp.title)" : "Enable \(exp.title)")
                    
                    Spacer()
                }
            }
            
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.systemGray6))
        )
        .opacity(isEnabled ? 1.0 : 0.6)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

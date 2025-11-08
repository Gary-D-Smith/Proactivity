//
//  proactivityApp.swift
//  proactivity
//
//  Created by Elizabeth Dorman on 10/12/25.
//

import SwiftUI
import SwiftData

@main
struct proactivityApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Item.self,
            Experience.self,
            User.self,
            FlowHistory.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            // Handle schema migration issues during development
            print("⚠️ ModelContainer creation failed, attempting to reset: \(error)")
            
            // Try to delete the existing store and create a new one
            let url = URL.applicationSupportDirectory.appending(path: "default.store")
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
                print("🗑️ Removed existing data store for schema update")
            }
            
            // Try again
            do {
                return try ModelContainer(for: schema, configurations: [modelConfiguration])
            } catch {
                fatalError("Could not create ModelContainer after reset: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            TabBar()
                .environment(ExperienceService(modelContext: sharedModelContainer.mainContext))
                .environment(UserService(modelContext: sharedModelContainer.mainContext))
                .environment(FlowHistoryService(modelContext: sharedModelContainer.mainContext))
                .environment(AnthropicService())
                .task {
                    await MainActor.run {
                        seedDefaultsIfEmpty(sharedModelContainer.mainContext)
                        // Sync latest flow history to widget on app launch
                        let flowHistoryService = FlowHistoryService(modelContext: sharedModelContainer.mainContext)
                        flowHistoryService.syncLatestExistingHistoryToWidget()
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}

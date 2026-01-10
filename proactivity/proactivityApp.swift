//
//  proactivityApp.swift
//  proactivity
//
//  Created by Elizabeth Dorman on 10/12/25.
//

import SwiftUI
import SwiftData

// MARK: - Firebase imports (uncomment when SDK added)
// import FirebaseCore

@main
struct proactivityApp: App {
    // App delegate for push notification handling
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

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
            print("ModelContainer creation failed, attempting to reset: \(error)")

            // Try to delete the existing store and create a new one
            let url = URL.applicationSupportDirectory.appending(path: "default.store")
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
                print("Removed existing data store for schema update")
            }

            // Try again
            do {
                return try ModelContainer(for: schema, configurations: [modelConfiguration])
            } catch {
                fatalError("Could not create ModelContainer after reset: \(error)")
            }
        }
    }()

    // Services
    @State private var firebaseService: FirebaseService?
    @State private var pushNotificationService: PushNotificationService?

    var body: some Scene {
        WindowGroup {
            TabBar()
                .environment(ExperienceService(modelContext: sharedModelContainer.mainContext))
                .environment(UserService(modelContext: sharedModelContainer.mainContext))
                .environment(FlowHistoryService(modelContext: sharedModelContainer.mainContext))
                .environment(AnthropicService())
                .environment(firebaseService)
                .environment(pushNotificationService)
                .task {
                    await setupServices()
                }
        }
        .modelContainer(sharedModelContainer)
    }

    // MARK: - Service Setup

    @MainActor
    private func setupServices() async {
        let context = sharedModelContainer.mainContext

        // Seed defaults
        seedDefaultsIfEmpty(context)

        // Initialize Firebase service
        let firebase = FirebaseService(modelContext: context)
        self.firebaseService = firebase

        // Initialize push notification service
        let push = PushNotificationService(modelContext: context)
        push.configure(firebaseService: firebase)
        self.pushNotificationService = push

        // Configure app delegate with services
        appDelegate.modelContext = context
        appDelegate.firebaseService = firebase
        appDelegate.pushNotificationService = push

        // Get current user and configure Firebase
        let userService = UserService(modelContext: context)
        if let userId = userService.currentUser?.userID {
            firebase.configure(userId: userId.uuidString)
        }

        // Sync widget
        let flowHistoryService = FlowHistoryService(modelContext: context)
        flowHistoryService.syncLatestExistingHistoryToWidget()

        // Request push notification permission
        _ = await push.requestAuthorization()
    }
}

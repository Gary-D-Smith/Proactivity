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
    @State private var processingStateService: ProcessingStateService?
    @State private var locationService: LocationService?

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabBar()
                .preferredColorScheme(.dark)
                .environment(ExperienceService(modelContext: sharedModelContainer.mainContext))
                .environment(UserService(modelContext: sharedModelContainer.mainContext))
                .environment(FlowHistoryService(modelContext: sharedModelContainer.mainContext))
                .environment(AnthropicService())
                .environment(\.firebaseService, firebaseService)
                .environment(\.pushNotificationService, pushNotificationService)
                .environment(\.processingStateService, processingStateService)
                .environment(\.locationService, locationService)
                .task {
                    await setupServices()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task {
                            await locationService?.updateAndPushContext()
                        }
                        locationService?.startPeriodicUpdates()
                    } else if newPhase == .background {
                        locationService?.stopPeriodicUpdates()
                    }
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

        // Initialize processing state service for real-time Firestore updates
        let processing = ProcessingStateService()
        self.processingStateService = processing

        // Configure app delegate with services
        appDelegate.modelContext = context
        appDelegate.firebaseService = firebase
        appDelegate.pushNotificationService = push

        // Get current user and configure Firebase
        let userService = UserService(modelContext: context)
        if let userId = userService.currentUser?.userID {
            firebase.configure(userId: userId.uuidString)

            // Initialize location service
            let location = LocationService()
            location.configure(userId: userId.uuidString)
            location.requestPermission()
            self.locationService = location
            await location.updateAndPushContext()
            location.startPeriodicUpdates()

            // Sync all experiences to Firebase on startup (idempotent upsert)
            Task {
                if let allExperiences = try? context.fetch(FetchDescriptor<Experience>()) {
                    for experience in allExperiences {
                        try? await firebase.syncExperience(experience)
                    }
                    print("[Startup] Synced \(allExperiences.count) experiences to Firebase")
                }
            }
        }

        // Sync enabled experiences to widget App Group
        if let allExperiences = try? context.fetch(FetchDescriptor<Experience>()) {
            let enabledIDs = userService.enabledExperienceIDs
            let widgetExperiences = allExperiences
                .filter { enabledIDs.contains($0.experience_ID) }
                .map { WidgetExperienceInfo(id: $0.experience_ID, title: $0.title, emoji: $0.img) }
            WidgetDataService.shared.syncAvailableExperiences(widgetExperiences)
        }

        // Sync widget
        let flowHistoryService = FlowHistoryService(modelContext: context)
        flowHistoryService.syncLatestExistingHistoryToWidget()

        // Fetch latest results from Firebase on startup
        if userService.currentUser != nil {
            do {
                _ = try await firebase.fetchLatestResults()
            } catch {
                print("Error fetching results on startup: \(error)")
            }
        }

        // Request push notification permission
        _ = await push.requestAuthorization()

        // If we have a pending FCM token, register now that Firebase is configured
        if let fcmToken = push.fcmToken {
            do {
                try await firebase.registerUser(fcmToken: fcmToken)
            } catch {
                print("Error registering user after setup: \(error)")
            }
        }
    }
}

//
//  proactivityApp.swift
//  proactivity
//
//  Created by Elizabeth Dorman on 10/12/25.
//

import SwiftUI
import SwiftData
import FirebaseAuth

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
    @State private var authService: AuthService?
    @State private var firebaseService: FirebaseService?
    @State private var pushNotificationService: PushNotificationService?
    @State private var processingStateService = ProcessingStateService()
    @State private var locationService: LocationService?
    @State private var userService: UserService?

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if let auth = authService {
                    AuthRootView()
                        .environment(auth)
                        .onChange(of: auth.currentFirebaseUID) { _, newUID in
                            Task {
                                userService?.refresh()
                                await handleAuthenticatedUserChange(uid: newUID)
                            }
                        }
                } else {
                    Color(hex: "212121").ignoresSafeArea()
                }
            }
            .preferredColorScheme(.dark)
            .environment(ExperienceService(modelContext: sharedModelContainer.mainContext))
            .environment(userService ?? UserService(modelContext: sharedModelContainer.mainContext))
            .environment(FlowHistoryService(modelContext: sharedModelContainer.mainContext))
            .environment(\.firebaseService, firebaseService)
            .environment(\.pushNotificationService, pushNotificationService)
            .environment(processingStateService)
            .environment(\.locationService, locationService)
            .task {
                await setupServices()
            }
            .onOpenURL { url in
                _ = Auth.auth().canHandle(url)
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

        // Initialize AuthService
        let auth = AuthService(modelContext: context)
        self.authService = auth

        // Initialize Firebase service
        let firebase = FirebaseService(modelContext: context)
        self.firebaseService = firebase

        // Initialize push notification service
        let push = PushNotificationService(modelContext: context)
        push.configure(firebaseService: firebase)
        self.pushNotificationService = push

        // processingStateService is initialized eagerly as a non-optional @State

        // Configure app delegate with services
        appDelegate.modelContext = context
        appDelegate.firebaseService = firebase
        appDelegate.pushNotificationService = push

        // Use Firebase Auth UID if signed in. We NO LONGER fall back to local UUID
        // to avoid creating "ghost" users in Firestore before the user has actually signed up.
        let userSvc = self.userService ?? UserService(modelContext: context)
        self.userService = userSvc
        
        if let userId = Auth.auth().currentUser?.uid {
            firebase.configure(userId: userId)

            // Initialize location service
            let location = LocationService()
            location.configure(userId: userId)
            location.requestPermission()
            self.locationService = location
            await location.updateAndPushContext()
            location.startPeriodicUpdates()
        }

        // Pull experience definitions from Firestore into local SwiftData
        if Auth.auth().currentUser != nil {
            Task {
                try? await firebase.fetchAndApplyExperiences()
            }
        }

        // Sync enabled experiences to widget App Group
        if let allExperiences = try? context.fetch(FetchDescriptor<Experience>()),
           let uSvc = userService {
            let enabledIDs = uSvc.enabledExperienceIDs
            let widgetExperiences = allExperiences
                .filter { enabledIDs.contains($0.experience_ID) }
                .map { WidgetExperienceInfo(id: $0.experience_ID, title: $0.title, emoji: $0.img) }
            WidgetDataService.shared.syncAvailableExperiences(widgetExperiences)
        }

        // Sync widget
        let flowHistoryService = FlowHistoryService(modelContext: context)
        flowHistoryService.syncLatestExistingHistoryToWidget()

        // Fetch latest results from Firebase on startup
        if Auth.auth().currentUser != nil {
            do {
                _ = try await firebase.fetchLatestResults()
            } catch {
                print("Error fetching results on startup: \(error)")
            }
        }

        // Request push notification permission
        _ = await push.requestAuthorization()

        // If we have a pending FCM token, register now that Firebase is configured
        if let fcmToken = push.fcmToken, firebase.isConfigured {
            do {
                try await firebase.registerUser(fcmToken: fcmToken)
            } catch {
                print("Error registering user after setup: \(error)")
            }
        }
    }

    @MainActor
    private func handleAuthenticatedUserChange(uid: String?) async {
        guard let firebaseService else { return }

        guard let uid else {
            locationService?.stopPeriodicUpdates()
            locationService = nil
            return
        }

        firebaseService.configure(userId: uid)

        if locationService == nil {
            let location = LocationService()
            location.requestPermission()
            self.locationService = location
        }

        locationService?.configure(userId: uid)
        await locationService?.updateAndPushContext()
        locationService?.startPeriodicUpdates()

        if let fcmToken = pushNotificationService?.fcmToken {
            do {
                try await firebaseService.registerUser(fcmToken: fcmToken)
            } catch {
                print("Error registering FCM token after auth state change: \(error)")
            }
        }
        
        // Update local user from SwiftData after potential Firestore load
        userService?.refresh()
        
        // Refresh experiences and fetch results after auth state change
        Task {
            _ = try? await firebaseService.fetchAndApplyExperiences()
            _ = try? await firebaseService.fetchLatestResults()
        }
    }
}

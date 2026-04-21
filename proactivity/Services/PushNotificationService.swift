//
//  PushNotificationService.swift
//  proactivity
//
//  Handles push notification registration and silent push handling
//

import Foundation
import UserNotifications
import SwiftData
import UIKit

// MARK: - Firebase imports
import FirebaseMessaging

/// Service for handling push notifications and FCM
@Observable
@MainActor
final class PushNotificationService: NSObject {
    private let modelContext: ModelContext
    private var firebaseService: FirebaseService?

    // Current FCM token
    private(set) var fcmToken: String?

    // Push notification authorization status
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        super.init()
    }

    // MARK: - Configuration

    /// Configure with FirebaseService for syncing
    func configure(firebaseService: FirebaseService) {
        self.firebaseService = firebaseService
    }

    // MARK: - Permission Request

    /// Request push notification permissions
    func requestAuthorization() async -> Bool {
        do {
            let center = UNUserNotificationCenter.current()

            // Request authorization for alerts, sounds, badges
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])

            // Update status
            let settings = await center.notificationSettings()
            self.authorizationStatus = settings.authorizationStatus

            // Register for remote notifications (needed for silent push even if denied)
            await registerForRemoteNotifications()

            return granted
        } catch {
            print("Error requesting notification authorization: \(error)")
            return false
        }
    }

    /// Check current authorization status
    func checkAuthorizationStatus() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        self.authorizationStatus = settings.authorizationStatus
    }

    // MARK: - Remote Notification Registration

    /// Register for remote notifications with APNs
    @MainActor
    private func registerForRemoteNotifications() async {
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Called when APNs registration succeeds
    func didRegisterForRemoteNotifications(deviceToken: Data) {
        // Pass to Firebase Messaging
        Messaging.messaging().apnsToken = deviceToken
    }

    /// Called when APNs registration fails
    func didFailToRegisterForRemoteNotifications(error: Error) {
        print("Failed to register for remote notifications: \(error)")
    }

    // MARK: - FCM Token Handling

    /// Called when FCM token is received/updated
    func didReceiveFCMToken(_ token: String) {
        self.fcmToken = token

        guard let firebaseService, firebaseService.isConfigured else {
            return
        }

        // Register with server
        Task {
            do {
                try await firebaseService.registerUser(fcmToken: token)
            } catch {
                print("Error registering FCM token with server: \(error)")
            }
        }
    }

    // MARK: - Silent Push Handling

    /// Handle incoming silent push notification
    func handleSilentPush(
        userInfo: [AnyHashable: Any],
        completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Check if this is our notification type
        guard let type = userInfo["type"] as? String, type == "new_result" else {
            completionHandler(.noData)
            return
        }

        // Fetch latest results from server
        Task {
            do {
                let results = try await firebaseService?.fetchLatestResults() ?? []

                if results.isEmpty {
                    completionHandler(.noData)
                } else {
                    // Sync to widget
                    syncToWidget()
                    completionHandler(.newData)
                }
            } catch {
                print("Error handling silent push: \(error)")
                completionHandler(.failed)
            }
        }
    }

    // MARK: - Widget Sync

    /// Trigger widget sync after receiving new data
    private func syncToWidget() {
        let flowHistoryService = FlowHistoryService(modelContext: modelContext)
        flowHistoryService.syncLatestExistingHistoryToWidget()
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension PushNotificationService: UNUserNotificationCenterDelegate {
    /// Handle notification when app is in foreground
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // For visible notifications, show banner and sound
        completionHandler([.banner, .sound])
    }

    /// Handle notification tap
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Handle navigation based on notification content if needed
        completionHandler()
    }
}

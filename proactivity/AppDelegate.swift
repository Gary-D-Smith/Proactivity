//
//  AppDelegate.swift
//  proactivity
//
//  App delegate for handling push notifications and Firebase setup
//

import UIKit
import UserNotifications
import SwiftData

// MARK: - Firebase imports
import FirebaseCore
import FirebaseMessaging
import FirebaseAuth

class AppDelegate: NSObject, UIApplicationDelegate {
    // Services - will be set from proactivityApp
    var modelContext: ModelContext?
    var firebaseService: FirebaseService?

    // FCM token - cached until service is ready
    private var pendingFCMToken: String?

    // Push notification service with didSet to forward pending token and set delegate
    var pushNotificationService: PushNotificationService? {
        didSet {
            // Set notification delegate now that service is ready
            if let service = pushNotificationService {
                UNUserNotificationCenter.current().delegate = service
            }

            // Forward pending FCM token if we have one
            if let token = pendingFCMToken, pushNotificationService != nil {
                Task { @MainActor in
                    pushNotificationService?.didReceiveFCMToken(token)
                }
                pendingFCMToken = nil
            }
        }
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        return .portrait
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Initialize Firebase
        FirebaseApp.configure()

        // Sign in anonymously so FirebaseStorage auth works (silent — no UI shown)
        if let current = Auth.auth().currentUser {
            print("[Auth] Already signed in anonymously: \(current.uid)")
        } else {
            Auth.auth().signInAnonymously { result, error in
                if let error { print("[Auth] Anonymous sign-in failed: \(error)") }
                else { print("[Auth] Signed in anonymously: \(result?.user.uid ?? "nil")") }
            }
        }

        // Set FCM messaging delegate
        Messaging.messaging().delegate = self

        // Set notification delegate (will be nil initially, set again in didSet)
        UNUserNotificationCenter.current().delegate = pushNotificationService

        return true
    }

    // MARK: - Remote Notification Registration

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        // CRITICAL: Set APNs token on Firebase Messaging FIRST
        // This must happen before FCM can generate a valid registration token
        Messaging.messaging().apnsToken = deviceToken

        pushNotificationService?.didRegisterForRemoteNotifications(deviceToken: deviceToken)

        // After setting APNs token, fetch a fresh FCM token
        // This ensures we get a valid token that's linked to the APNs token
        Messaging.messaging().token { [weak self] token, error in
            if let error = error {
                print("Error fetching FCM token: \(error)")
                return
            }
            if let token = token {
                // Forward to service
                if let service = self?.pushNotificationService {
                    Task { @MainActor in
                        service.didReceiveFCMToken(token)
                    }
                } else {
                    self?.pendingFCMToken = token
                }
            }
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("Failed to register for remote notifications: \(error)")
        pushNotificationService?.didFailToRegisterForRemoteNotifications(error: error)
    }

    // MARK: - Silent Push Notification Handling

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Handle silent push notification
        if let service = pushNotificationService {
            service.handleSilentPush(
                userInfo: userInfo,
                completionHandler: completionHandler
            )
        } else {
            completionHandler(.failed)
        }
    }
}

// MARK: - Firebase Messaging Delegate

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }

        // If service is ready, forward immediately; otherwise cache for later
        if let service = pushNotificationService {
            Task { @MainActor in
                service.didReceiveFCMToken(token)
            }
        } else {
            pendingFCMToken = token
        }
    }
}

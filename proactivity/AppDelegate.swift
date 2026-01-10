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

class AppDelegate: NSObject, UIApplicationDelegate {
    // Services - will be set from proactivityApp
    var modelContext: ModelContext?
    var pushNotificationService: PushNotificationService?
    var firebaseService: FirebaseService?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Initialize Firebase
        FirebaseApp.configure()

        // Set FCM messaging delegate
        Messaging.messaging().delegate = self

        // Set notification delegate
        UNUserNotificationCenter.current().delegate = pushNotificationService

        print("AppDelegate: didFinishLaunchingWithOptions")
        return true
    }

    // MARK: - Remote Notification Registration

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        pushNotificationService?.didRegisterForRemoteNotifications(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        pushNotificationService?.didFailToRegisterForRemoteNotifications(error: error)
    }

    // MARK: - Silent Push Notification Handling

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Handle silent push notification
        pushNotificationService?.handleSilentPush(
            userInfo: userInfo,
            completionHandler: completionHandler
        )
    }
}

// MARK: - Firebase Messaging Delegate

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        print("FCM token received in AppDelegate: \(token.prefix(20))...")

        Task { @MainActor in
            pushNotificationService?.didReceiveFCMToken(token)
        }
    }
}

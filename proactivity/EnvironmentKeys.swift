//
//  EnvironmentKeys.swift
//  proactivity
//
//  Environment keys for optional services
//

import SwiftUI

// MARK: - FirebaseService Environment Key

private struct FirebaseServiceKey: EnvironmentKey {
    static let defaultValue: FirebaseService? = nil
}

extension EnvironmentValues {
    var firebaseService: FirebaseService? {
        get { self[FirebaseServiceKey.self] }
        set { self[FirebaseServiceKey.self] = newValue }
    }
}

// MARK: - PushNotificationService Environment Key

private struct PushNotificationServiceKey: EnvironmentKey {
    static let defaultValue: PushNotificationService? = nil
}

extension EnvironmentValues {
    var pushNotificationService: PushNotificationService? {
        get { self[PushNotificationServiceKey.self] }
        set { self[PushNotificationServiceKey.self] = newValue }
    }
}

// MARK: - LocationService Environment Key

private struct LocationServiceKey: EnvironmentKey {
    static let defaultValue: LocationService? = nil
}

extension EnvironmentValues {
    var locationService: LocationService? {
        get { self[LocationServiceKey.self] }
        set { self[LocationServiceKey.self] = newValue }
    }
}

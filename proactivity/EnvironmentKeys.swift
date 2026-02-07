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

// MARK: - ProcessingStateService Environment Key

private struct ProcessingStateServiceKey: EnvironmentKey {
    static let defaultValue: ProcessingStateService? = nil
}

extension EnvironmentValues {
    var processingStateService: ProcessingStateService? {
        get { self[ProcessingStateServiceKey.self] }
        set { self[ProcessingStateServiceKey.self] = newValue }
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

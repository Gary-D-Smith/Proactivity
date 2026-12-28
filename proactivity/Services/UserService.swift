//
//  UserService.swift
//  proactivity
//
//  Created by Gary Smith on 11/1/25.
//

import FirebaseAuth
import FirebaseFirestore
import Foundation
import SwiftData
import WidgetKit

@Observable
@MainActor
class UserService {
    var currentUser: User?
    
    private var modelContext: ModelContext
    
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        refresh()
    }
    
    /// Refresh the current user from SwiftData.
    func refresh() {
        do {
            let users = try modelContext.fetch(FetchDescriptor<User>())
            currentUser = users.first
        } catch {
            print("Failed to load user: \(error)")
        }
    }
    
    /// Global pause state — true means all experience triggers are suspended
    var isPaused: Bool {
        currentUser?.isPaused ?? false
    }

    func setPaused(_ paused: Bool) {
        guard let user = currentUser else { return }
        user.isPaused = paused
        user.updatedAt = .now
        do {
            try modelContext.save()
        } catch {
            print("Failed to save pause state: \(error)")
        }
        syncPauseState()
    }

    /// Tell the server, which skips scheduled runs while paused.
    /// Firestore queues the write and retries it if the device is offline.
    func syncPauseState() {
        guard let user = currentUser, let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore().collection("users").document(uid).setData(
            ["isPaused": user.isPaused, "updatedAt": FieldValue.serverTimestamp()],
            merge: true
        ) { error in
            if let error { print("Failed to sync pause state: \(error)") }
        }
    }

    /// Get enabled experience IDs
    var enabledExperienceIDs: [UUID] {
        currentUser?.enabledExperienceIDs ?? []
    }
    
    /// Check if a specific experience is enabled
    func isExperienceEnabled(_ experienceID: UUID) -> Bool {
        currentUser?.isExperienceEnabled(experienceID) ?? false
    }
    
    /// Toggle an experience's enabled state (local only)
    func toggleExperience(_ experienceID: UUID) {
        guard let user = currentUser else { return }

        user.toggleExperience(experienceID)

        do {
            try modelContext.save()
        } catch {
            print("Failed to save user experience toggle: \(error)")
        }
    }

    /// Toggle an experience's enabled state with Firebase sync and Cloud Tasks scheduling
    /// Use this for interval/scheduled experiences that need server-side processing
    func toggleExperienceWithSync(
        _ experienceID: UUID,
        experience: Experience?,
        firebaseService: FirebaseService?,
        pushService: PushNotificationService? = nil
    ) async {
        guard let user = currentUser else {
            print("[UserService] toggleExperienceWithSync: No current user")
            return
        }

        let wasEnabled = user.isExperienceEnabled(experienceID)
        user.toggleExperience(experienceID)
        let isNowEnabled = user.isExperienceEnabled(experienceID)

        print("[UserService] Toggle experience \(experienceID.uuidString): \(wasEnabled) -> \(isNowEnabled)")
        print("[UserService] Enabled IDs after toggle: \(user.enabledExperienceIDs.map { $0.uuidString })")

        do {
            try modelContext.save()

            // Sync to Firebase
            guard let firebase = firebaseService else {
                print("[UserService] WARNING: firebaseService is nil, cannot sync to Firebase!")
                return
            }

            // First ensure user is registered in Firebase (required before other operations)
            // Use FCM token if available, or simulator placeholder
            let fcmToken = pushService?.fcmToken ?? "simulator-token-\(user.userID.uuidString)"
            try await firebase.registerUser(fcmToken: fcmToken)

            if isNowEnabled, let exp = experience {
                // Schedule the trigger using Cloud Tasks
                if let triggerSpec = try? JSONDecoder().decode(TriggerSpec.self, from: exp.triggerJSON),
                   triggerSpec.type == "interval",
                   let intervalMinutes = triggerSpec.intervalMinutes {
                    print("[UserService] Scheduling Cloud Task for experience every \(intervalMinutes) minutes")
                    try await firebase.scheduleExperienceTrigger(
                        experienceId: experienceID.uuidString,
                        intervalMinutes: intervalMinutes
                    )
                }
            }

            // If disabling, cancel any scheduled triggers
            if !isNowEnabled {
                print("[UserService] Cancelling Cloud Task for experience")
                try await firebase.cancelExperienceTrigger(experienceId: experienceID.uuidString)
            }

            // Update enabled experiences list on server — must happen before runExperienceNow
            // so the server sees the experience as enabled when it checks
            print("[UserService] Syncing enabled experiences to Firebase: \(user.enabledExperienceIDs.map { $0.uuidString })")
            try await firebase.updateEnabledExperiences(user.enabledExperienceIDs)
            print("[UserService] Successfully synced enabled experiences to Firebase")

            // Run immediately on enable so user sees a result right away, unless paused.
            // Skip for condition-based triggers (weather, location_change) — those should
            // only fire when real-world conditions are actually met.
            if isNowEnabled, !user.isPaused, let exp = experience,
               let triggerSpec = try? JSONDecoder().decode(TriggerSpec.self, from: exp.triggerJSON),
               triggerSpec.type != "weather" && triggerSpec.type != "location_change" {
                print("[UserService] Triggering immediate run for newly enabled experience")
                do {
                    try await firebase.runExperienceNow(experienceId: experienceID.uuidString)
                } catch {
                    // It's still enabled, so carry on and update the widget
                    print("[UserService] First run failed: \(error)")
                }
            }

            // Re-sync widget experience picker with updated enabled list
            if let allExperiences = try? modelContext.fetch(FetchDescriptor<Experience>()) {
                let enabledIDs = user.enabledExperienceIDs
                let widgetExperiences = allExperiences
                    .filter { enabledIDs.contains($0.experience_ID) }
                    .map { WidgetExperienceInfo(id: $0.experience_ID, title: $0.title, emoji: $0.img) }
                WidgetDataService.shared.syncAvailableExperiences(widgetExperiences)
                WidgetCenter.shared.reloadTimelines(ofKind: "proactivityWidget")
            }
        } catch {
            print("[UserService] ERROR: Failed to save/sync user experience toggle: \(error)")
        }
    }
    
    /// Enable an experience
    func enableExperience(_ experienceID: UUID) {
        guard let user = currentUser else { return }
        
        user.enableExperience(experienceID)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save user experience enable: \(error)")
        }
    }
    
    /// Disable an experience
    func disableExperience(_ experienceID: UUID) {
        guard let user = currentUser else { return }
        
        user.disableExperience(experienceID)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save user experience disable: \(error)")
        }
    }
    
    /// Sync experiences - can be used to enable all experiences or reset state
    /// Note: Experience.isEnabled has been removed - all state is managed via User.enabledExperienceIDs
    func syncWithExperiences(_ experiences: [Experience]) {
        guard let user = currentUser else { return }
        
        // Clear current enabled experiences
        user.enabledExperienceIDs.removeAll()
        
        // Optionally enable all experiences by default
        // for experience in experiences {
        //     user.enableExperience(experience.experience_ID)
        // }
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to sync user experiences: \(error)")
        }
    }
    
    /// Update user's name
    func updateUserName(firstName: String?, lastName: String?) {
        guard let user = currentUser else { return }
        
        user.updateName(firstName: firstName, lastName: lastName)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save user name update: \(error)")
        }
    }
    
    /// Update user's phone number
    func updatePhoneNumber(_ phoneNumber: String?) {
        guard let user = currentUser else { return }
        
        user.phoneNumber = phoneNumber
        user.updatedAt = .now
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save user phone number update: \(error)")
        }
    }
}
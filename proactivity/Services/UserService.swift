//
//  UserService.swift
//  proactivity
//
//  Created by Gary Smith on 11/1/25.
//

import Foundation
import SwiftData

@Observable
@MainActor
class UserService {
    var currentUser: User?
    
    private var modelContext: ModelContext
    
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        loadOrCreateCurrentUser()
    }
    
    /// Load the current user or create one if none exists
    private func loadOrCreateCurrentUser() {
        let descriptor = FetchDescriptor<User>()
        
        do {
            let users = try modelContext.fetch(descriptor)
            if let existingUser = users.first {
                currentUser = existingUser
            } else {
                // Create a new user if none exists
                let newUser = User()
                modelContext.insert(newUser)
                try modelContext.save()
                currentUser = newUser
            }
        } catch {
            print("Failed to load user: \(error)")
            // Fallback: create a new user
            let newUser = User()
            modelContext.insert(newUser)
            currentUser = newUser
            do {
                try modelContext.save()
            } catch {
                print("Failed to save new user: \(error)")
            }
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
    
    /// Toggle an experience's enabled state
    func toggleExperience(_ experienceID: UUID) {
        guard let user = currentUser else { return }
        
        user.toggleExperience(experienceID)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to save user experience toggle: \(error)")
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
//
//  UserModel.swift
//  proactivity
//
//  Created by Gary Smith on 11/1/25.
//

import Foundation
import SwiftData

@Model
final class User {
    @Attribute(.unique) var userID: UUID
    var firstName: String?
    var lastName: String?
    var phoneNumber: String?
    var dateJoined: Date
    
    // Store as Data instead of Array<UUID>
    private var enabledExperienceIDsData: Data

    // Global pause flag — suspends all experience triggers without disabling them
    var isPaused: Bool = false

    // Bookkeeping
    var createdAt: Date
    var updatedAt: Date
    
    // Computed property to access the array
    var enabledExperienceIDs: [UUID] {
        get {
            guard let uuids = try? JSONDecoder().decode([UUID].self, from: enabledExperienceIDsData) else {
                return []
            }
            return uuids
        }
        set {
            enabledExperienceIDsData = (try? JSONEncoder().encode(newValue)) ?? Data()
            updatedAt = .now
        }
    }
    
    init(
        userID: UUID = UUID(),
        firstName: String? = nil,
        lastName: String? = nil,
        phoneNumber: String? = nil,
        dateJoined: Date = .now,
        enabledExperienceIDs: [UUID] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.userID = userID
        self.firstName = firstName
        self.lastName = lastName
        self.phoneNumber = phoneNumber
        self.dateJoined = dateJoined
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        
        // Encode the array as Data
        self.enabledExperienceIDsData = (try? JSONEncoder().encode(enabledExperienceIDs)) ?? Data()
    }
    
    // Computed properties
    var fullName: String {
        let components = [firstName, lastName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return components.isEmpty ? "Unknown User" : components.joined(separator: " ")
    }
    
    var displayName: String {
        if let firstName = firstName?.trimmingCharacters(in: .whitespacesAndNewlines), !firstName.isEmpty {
            return firstName
        }
        return fullName
    }
    
    // Convenience methods for updating user info
    func updateName(firstName: String?, lastName: String?) {
        self.firstName = firstName
        self.lastName = lastName
        self.updatedAt = .now
    }
    
    // Convenience methods
    func isExperienceEnabled(_ experienceID: UUID) -> Bool {
        enabledExperienceIDs.contains(experienceID)
    }
    
    func enableExperience(_ experienceID: UUID) {
        var currentIDs = enabledExperienceIDs
        if !currentIDs.contains(experienceID) {
            currentIDs.append(experienceID)
            enabledExperienceIDs = currentIDs
        }
    }
    
    func disableExperience(_ experienceID: UUID) {
        var currentIDs = enabledExperienceIDs
        currentIDs.removeAll { $0 == experienceID }
        enabledExperienceIDs = currentIDs
    }
    
    func toggleExperience(_ experienceID: UUID) {
        if isExperienceEnabled(experienceID) {
            disableExperience(experienceID)
        } else {
            enableExperience(experienceID)
        }
    }
}
//
//  ExperienceService.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

@Observable
class ExperienceService {
    var modelContext: ModelContext?
    
    init(modelContext: ModelContext? = nil) {
        self.modelContext = modelContext
    }
    
    // Get all enabled experiences
    func getEnabledExperiences() -> [Experience] {
        guard let context = modelContext else { return [] }
        
        let descriptor = FetchDescriptor<Experience>(
            predicate: #Predicate { $0.isEnabled == true },
            sortBy: [SortDescriptor(\.title)]
        )
        
        do {
            return try context.fetch(descriptor)
        } catch {
            print("Failed to fetch enabled experiences: \(error)")
            return []
        }
    }
    
    // Get count of enabled experiences
    func enabledCount() -> Int {
        guard let context = modelContext else { return 0 }
        
        let descriptor = FetchDescriptor<Experience>(
            predicate: #Predicate { $0.isEnabled == true }
        )
        
        do {
            return try context.fetchCount(descriptor)
        } catch {
            print("Failed to fetch enabled count: \(error)")
            return 0
        }
    }
    
    // Toggle an experience
    func toggleExperience(_ experience: Experience) {
        experience.isEnabled.toggle()
        experience.updatedAt = .now
        
        do {
            try modelContext?.save()
        } catch {
            print("Failed to save experience toggle: \(error)")
        }
    }
}
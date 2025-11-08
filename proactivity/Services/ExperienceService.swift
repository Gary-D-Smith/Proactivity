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
    
    // Note: Experience enabled/disabled state is now managed via UserService
    // This service can be used for other experience-related operations if needed
}
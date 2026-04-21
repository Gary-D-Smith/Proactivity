//
//  ExperienceModel.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import Foundation
import SwiftData

@Model
final class Experience {
    // Required fields (exact names you requested, Swift-friendly casing)
    @Attribute(.unique) var experience_ID: UUID
    var title: String
    var descrip: String
    var img: String

    // JSON blobs
    var triggerJSON: Data
    var flowJSON: Data
    var outputSpecsJSON: Data
    var exampleJSON: Data

    // Foreign key placeholder
    var creator_ID: UUID

    // Category grouping — nil means uncategorised / legacy
    var category: String?

    // Bookkeeping
    var createdAt: Date
    var updatedAt: Date

    var colorHex: String?

    // Curated sample output shown in the detail sheet before any live run
    var sampleOutput: String?

    // Designated initializer accepting raw Data
    init(
        experience_ID: UUID = UUID(),
        title: String,
        descrip: String,
        img: String,
        triggerJSON: Data,
        flowJSON: Data,
        creator_ID: UUID,
        outputSpecsJSON: Data,
        exampleJSON: Data,
        category: String? = nil,
        colorHex: String? = "#FF8F1F",
        sampleOutput: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.experience_ID = experience_ID
        self.title = title
        self.descrip = descrip
        self.img = img
        self.triggerJSON = triggerJSON
        self.flowJSON = flowJSON
        self.creator_ID = creator_ID
        self.outputSpecsJSON = outputSpecsJSON
        self.exampleJSON = exampleJSON
        self.category = category
        self.colorHex = colorHex
        self.sampleOutput = sampleOutput
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

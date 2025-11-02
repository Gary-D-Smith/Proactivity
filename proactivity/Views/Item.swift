//
//  Item.swift
//  proactivity
//
//  Created by Elizabeth Dorman on 10/12/25.
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class Item {
    var timestamp: Date
    var title: String
    var experienceID: UUID?
    
    init(timestamp: Date, title: String = "Untitled", experienceID: UUID? = nil) {
        self.timestamp = timestamp
        self.title = title
        self.experienceID = experienceID
    }
}

// MARK: - Item UI Components

struct ItemRow: View {
    let item: Item
    let experience: Experience?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Experience caption bar if available
            if let experience = experience {
                ItemExperienceCaptionBar(experience: experience)
            }
            
            // Main item content
            ItemMainContent(item: item)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }
}

private struct ItemExperienceCaptionBar: View {
    let experience: Experience
    
    var body: some View {
        HStack {
            // Use the experience's img field for the icon
            Text(experience.img)
                .font(.caption)
            
            Text(experience.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ItemMainContent: View {
    let item: Item
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.headline)
                .lineLimit(1)
            Text("Ran \(item.timestamp.formatted(date: .abbreviated, time: .shortened))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

//
//  HomeView.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Item.timestamp, order: .reverse) private var items: [Item]
    @Query private var experiences: [Experience]
    
    var body: some View {
        NavigationStack { 
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Section header
                    HStack {
                        Text("Recent Activity")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    
                    // Items
                    if items.isEmpty {
                        Text("No recent activity")
                            .foregroundStyle(.secondary)
                            .font(.body)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 32)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(items, id: \.timestamp) { item in
                                ItemRow(
                                    item: item,
                                    experience: experiences.first(where: { $0.experience_ID == item.experienceID })
                                )
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.top, 16)
            }
            .navigationTitle("Home")
        }
    }
}

#Preview {
    HomeView()
        .modelContainer(for: [Item.self, Experience.self], inMemory: true)
}


//
//  ExperienceButton.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

// Button view for experiences
struct ExperienceButton: View {
    let experience: Experience
    
    var body: some View {
        HStack(spacing: 12) {
            Text(experience.img)
                .font(.title2)
            
            Text(experience.title)
                .font(.headline)
                .foregroundStyle(.primary)
            
            Spacer()
            
            Button(action: {
                // TODO: Trigger chat completion flow
                print("Triggered experience: \(experience.title)")
            }) {
                Text("RUN")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.black, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}


//
//  ExperienceButton.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import SwiftUI
import SwiftData

// Wrapper to handle binding state
struct ExperienceButtonWrapper: View {
    let experience: Experience
    @Binding var runningExperienceID: UUID?
    
    var body: some View {
        ExperienceButton(
            experience: experience,
            isRunning: Binding(
                get: { runningExperienceID == experience.experience_ID },
                set: { if !$0 { runningExperienceID = nil } }
            ),
            onRun: {
                runningExperienceID = experience.experience_ID
            }
        )
    }
}

// Button view for experiences
struct ExperienceButton: View {
    let experience: Experience
    @Environment(AnthropicService.self) private var anthropicService
    @Environment(FlowHistoryService.self) private var flowHistoryService
    @Environment(UserService.self) private var userService
    @Binding var isRunning: Bool
    let onRun: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Text(experience.img)
                .font(.title2)
            
            Text(experience.title)
                .font(.headline)
                .foregroundStyle(.primary)
            
            Spacer()
            
            Button(action: {
                onRun()
                Task {
                    await runExperience()
                }
            }) {
                if isRunning {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                } else {
                    Text("RUN")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)
            .background(.black, in: RoundedRectangle(cornerRadius: 8))
            .disabled(isRunning)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
    
    private func runExperience() async {
        await MainActor.run {
            isRunning = true
        }
        
        defer {
            Task { @MainActor in
                isRunning = false
            }
        }
        
        do {
            // Get the prompt from flowJSON
            struct FlowSpec: Codable { let prompt: String }
            guard let flowSpec = try? JSONDecoder().decode(FlowSpec.self, from: experience.flowJSON) else {
                print("Failed to decode flowJSON")
                return
            }
            
            // Call Anthropic API (returns JSON: {"emoji": "...", "message": "..."})
            let response = try await anthropicService.createChatCompletion(prompt: flowSpec.prompt)

            // Parse structured JSON response from tool use (guaranteed clean JSON)
            let basicOutput: BasicOutput
            if let responseData = response.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(BasicOutput.self, from: responseData) {
                basicOutput = parsed
            } else {
                basicOutput = BasicOutput(style: "basic", emoji: nil, message: response)
            }
            let outputData = try JSONEncoder().encode(basicOutput)
            
            // Get current user
            guard let userID = userService.currentUser?.userID else {
                print("No current user found")
                return
            }
            
            // Save to FlowHistory
            _ = flowHistoryService.createHistoryEntry(
                experienceID: experience.experience_ID,
                userID: userID,
                title: experience.title,
                outputData: outputData
            )
            
            // Clear running state after a brief delay to allow UI to update
            try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds
        } catch {
            print("Failed to run experience: \(error)")
        }
    }
}


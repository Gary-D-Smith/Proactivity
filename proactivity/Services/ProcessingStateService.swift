//
//  ProcessingStateService.swift
//  proactivity
//
//  Service for real-time processing state updates via Firestore listeners
//

import Foundation
import FirebaseFirestore

/// Processing state for an experience execution
enum ProcessingState: String, Codable {
    case idle
    case processing
    case completed
    case failed
}

/// Data about the current state of an experience's processing
struct ExperienceProcessingInfo: Equatable {
    let experienceId: String
    let state: ProcessingState
    let lastResult: String?
    let generatedAt: Date?
    let error: String?
}

/// Service for monitoring real-time processing state of experiences via Firestore listeners
@Observable
@MainActor
final class ProcessingStateService {
    private var listeners: [String: ListenerRegistration] = [:]
    private(set) var processingStates: [String: ExperienceProcessingInfo] = [:]

    private var db: Firestore { Firestore.firestore() }

    /// Start listening to processing state changes for an experience
    func listenToExperienceState(userId: String, experienceId: String) {
        // Don't create duplicate listeners
        if listeners[experienceId] != nil {
            return
        }

        let listener = db.collection("userResults")
            .document(userId)
            .collection("latest")
            .document(experienceId)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self = self else { return }

                if let error = error {
                    print("Error listening to experience state: \(error)")
                    return
                }

                guard let data = snapshot?.data() else {
                    // Document doesn't exist yet - set to idle
                    Task { @MainActor in
                        self.processingStates[experienceId] = ExperienceProcessingInfo(
                            experienceId: experienceId,
                            state: .idle,
                            lastResult: nil,
                            generatedAt: nil,
                            error: nil
                        )
                    }
                    return
                }

                Task { @MainActor in
                    self.updateStateFromSnapshot(experienceId: experienceId, data: data)
                }
            }

        listeners[experienceId] = listener
    }

    /// Stop listening to a specific experience's state
    func stopListening(experienceId: String) {
        listeners[experienceId]?.remove()
        listeners.removeValue(forKey: experienceId)
    }

    /// Stop all listeners (call when view disappears or user logs out)
    func stopAllListeners() {
        for (_, listener) in listeners {
            listener.remove()
        }
        listeners.removeAll()
    }

    /// Get the current state for an experience
    func getState(for experienceId: String) -> ProcessingState {
        processingStates[experienceId]?.state ?? .idle
    }

    /// Get full processing info for an experience
    func getProcessingInfo(for experienceId: String) -> ExperienceProcessingInfo? {
        processingStates[experienceId]
    }

    /// Optimistically mark an experience as loading before Firestore responds.
    /// Called when an experience is enabled from ExploreView so the skeleton
    /// appears on HomeView immediately. Firestore will overwrite this once it fires.
    func markAsLoading(_ experienceId: String) {
        processingStates[experienceId] = ExperienceProcessingInfo(
            experienceId: experienceId,
            state: .processing,
            lastResult: nil,
            generatedAt: nil,
            error: nil
        )
    }

    /// Extinguishes the processing state forcefully.
    func clearProcessingState(_ experienceId: String) {
        let info = processingStates[experienceId]
        processingStates[experienceId] = ExperienceProcessingInfo(
            experienceId: experienceId,
            state: .idle,
            lastResult: info?.lastResult,
            generatedAt: info?.generatedAt,
            error: info?.error
        )
    }

    // MARK: - Private

    private func updateStateFromSnapshot(experienceId: String, data: [String: Any]) {
        let stateString = data["processingState"] as? String ?? "idle"
        let newState = ProcessingState(rawValue: stateString) ?? .idle

        let currentState = processingStates[experienceId]?.state ?? .idle
        
        // Prevent late Firestore websockets from pulling a terminated run back into loading
        if newState == .processing && currentState == .idle {
            // We manually cleared it, ignore this late packet
            return
        }

        let result = data["result"] as? String

        var generatedAt: Date?
        if let timestamp = data["generatedAt"] as? Timestamp {
            generatedAt = timestamp.dateValue()
        }

        let error = data["error"] as? String

        processingStates[experienceId] = ExperienceProcessingInfo(
            experienceId: experienceId,
            state: newState,
            lastResult: result,
            generatedAt: generatedAt,
            error: error
        )
    }
}

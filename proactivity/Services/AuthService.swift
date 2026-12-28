//
//  AuthService.swift
//  proactivity
//

import CryptoKit
import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import SwiftData
import SwiftUI
import WidgetKit

@Observable
@MainActor
class AuthService {
    var isAuthenticated: Bool = false
    var currentFirebaseUID: String?
    var isLoading: Bool = false
    var errorMessage: String?

    private var modelContext: ModelContext
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        setupAuthStateListener()
    }

    // MARK: - Auth State

    private func setupAuthStateListener() {
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.currentFirebaseUID = user?.uid
                
                if let user {
                    self.adoptStableUserID(for: user.uid)

                    // We are signed in to Firebase, but check if we have a local profile
                    // before considering the user "authenticated" in the UI sense.
                    let localUsers = try? self.modelContext.fetch(FetchDescriptor<User>())
                    let hasLocalProfile = !(localUsers?.isEmpty ?? true)
                    
                    // If we have a local profile, we're fully authenticated.
                    // If not, we might be a new user (stay on login flow).
                    self.isAuthenticated = hasLocalProfile
                } else {
                    self.isAuthenticated = false
                }
            }
        }
    }

    // MARK: - Phone Auth Step 1: Send SMS

    /// Returns the verificationID needed for step 2.
    func sendSMSCode(phoneNumber: String) async throws -> String {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let normalizedPhoneNumber = try normalizedE164PhoneNumber(from: phoneNumber)
            print("[AuthService] Attempting to verify phone: \(normalizedPhoneNumber)")

            return try await withCheckedThrowingContinuation { continuation in
                PhoneAuthProvider.provider().verifyPhoneNumber(normalizedPhoneNumber, uiDelegate: nil) { verificationID, error in
                    if let error {
                        print("[AuthService] ERROR from verifyPhoneNumber: \(error.localizedDescription)")
                        self.errorMessage = error.localizedDescription
                        continuation.resume(throwing: error)
                    } else if let id = verificationID {
                        print("[AuthService] Successfully sent SMS. Verification ID: \(id)")
                        continuation.resume(returning: id)
                    } else {
                        self.errorMessage = "Unexpected response from auth provider"
                        continuation.resume(throwing: AuthError.unexpectedResponse)
                    }
                }
            }
        } catch {
            self.errorMessage = error.localizedDescription
            throw error
        }
    }

    // MARK: - Phone Auth Step 2: Verify Code

    /// Returns `true` if this is a new user with no completed Firestore profile (needs ProfileSetupView).
    func verifySMSCode(verificationID: String, code: String) async throws -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let credential = PhoneAuthProvider.provider().credential(
                withVerificationID: verificationID,
                verificationCode: code
            )

            let result = try await Auth.auth().signIn(with: credential)
            let uid = result.user.uid
            currentFirebaseUID = uid

            // Check for existing Firestore profile
            let isNewUser = try await loadProfileFromFirestore(uid: uid)
            
            // Only set authenticated if it's an existing user with a complete profile.
            // New users must complete profile setup first.
            if !isNewUser {
                try? await Task.sleep(nanoseconds: 800_000_000)
                withAnimation(.spring(response: 0.8, dampingFraction: 0.85)) {
                    self.isAuthenticated = true
                }
            } else {
                self.isAuthenticated = false
            }
            
            return isNewUser
        } catch {
            self.errorMessage = error.localizedDescription
            throw error
        }
    }

    // MARK: - Profile Setup (new users only)

    func saveProfile(firstName: String, lastName: String, phoneNumber: String? = nil) async throws {
        guard let uid = Auth.auth().currentUser?.uid else {
            throw AuthError.notAuthenticated
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        // Use passed phone number, or get from Auth, or fall back to empty
        let phone = phoneNumber ?? Auth.auth().currentUser?.phoneNumber ?? ""

        do {
            print("[AuthService] Saving profile for UID: \(uid)")
            let db = Firestore.firestore()
            let profileData: [String: Any] = [
                "firstName": firstName,
                "lastName": lastName,
                "phoneNumber": phone,
                "dateJoined": Timestamp(date: Date()),
                "createdAt": Timestamp(date: Date()),
                "uid": uid,
                "updatedAt": Timestamp(date: Date())
            ]
            
            // Use merge: true to avoid overwriting the fcmToken if it was already set by registerUser
            try await db.collection("users").document(uid).setData(profileData, merge: true)
            print("[AuthService] Successfully saved profile to Firestore")

            clearLocalUsers()
            let user = User(
                userID: Self.stableUserID(for: uid),
                firstName: firstName.isEmpty ? nil : firstName,
                lastName: lastName.isEmpty ? nil : lastName,
                phoneNumber: phone.isEmpty ? nil : phone
            )
            modelContext.insert(user)
            try modelContext.save()
            
            // Profile saved, now we can proceed to the app
            try? await Task.sleep(nanoseconds: 800_000_000) // 0.8s delay for visual feedback
            withAnimation(.spring(response: 0.8, dampingFraction: 0.85)) {
                self.isAuthenticated = true
            }
        } catch {
            self.errorMessage = error.localizedDescription
            print("[AuthService] ERROR in saveProfile: \(error)")
            throw error
        }
    }

    // MARK: - Delete Account

    /// Permanently deletes the account and its data on the server, then on this device.
    func deleteAccount() async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw AuthError.notAuthenticated }

        isLoading = true
        defer { isLoading = false }

        // The server does the deleting: the app isn't allowed to remove results or photos
        _ = try await Functions.functions().httpsCallable("deleteAccount").call(["userId": uid])

        let localID = Self.stableUserID(for: uid)
        try? modelContext.delete(
            model: FlowHistory.self,
            where: #Predicate { $0.userID == localID }
        )
        WidgetDataService.shared.clearAll()
        WidgetCenter.shared.reloadAllTimelines()
        try signOut()
    }

    // MARK: - Sign Out

    func signOut() throws {
        try Auth.auth().signOut()
        clearLocalUsers()
        try? modelContext.save()
        isAuthenticated = false
        currentFirebaseUID = nil
    }

    // MARK: - Private Helpers

    /// Loads Firestore profile for `uid` into SwiftData. Returns `true` if no profile or incomplete profile existed.
    @discardableResult
    private func loadProfileFromFirestore(uid: String) async throws -> Bool {
        let db = Firestore.firestore()
        let doc = try await db.collection("users").document(uid).getDocument()

        guard doc.exists, let data = doc.data() else {
            return true // new user — no doc at all
        }
        
        // Even if the document exists, if it doesn't have a name, it's just a skeleton from registerUser.
        // We should treat this as a "new user" so they are forced to enter their name.
        guard let firstName = data["firstName"] as? String, !firstName.isEmpty else {
            return true
        }

        clearLocalUsers()
        let phone = Auth.auth().currentUser?.phoneNumber
        
        // Restore enabled experiences and pause state
        let isPaused = data["isPaused"] as? Bool ?? false
        let enabledIDsStrings = data["enabledExperienceIds"] as? [String] ?? []
        let enabledIDs = enabledIDsStrings.compactMap { UUID(uuidString: $0) }
        
        let user = User(
            userID: Self.stableUserID(for: uid),
            firstName: firstName,
            lastName: data["lastName"] as? String,
            phoneNumber: data["phoneNumber"] as? String ?? phone,
            dateJoined: (data["dateJoined"] as? Timestamp)?.dateValue() ?? Date(),
            enabledExperienceIDs: enabledIDs
        )
        user.isPaused = isPaused
        
        modelContext.insert(user)
        try modelContext.save()
        return false // existing user with complete profile
    }

    /// The same account always gets the same local ID, so history saved on this
    /// device is still theirs after signing out and back in.
    private static func stableUserID(for uid: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(uid.utf8)))
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// Moves a profile created with a random ID, and its history, to the stable one.
    private func adoptStableUserID(for uid: String) {
        let stableID = Self.stableUserID(for: uid)
        guard let user = try? modelContext.fetch(FetchDescriptor<User>()).first,
              user.userID != stableID else { return }
        let oldID = user.userID
        let history = (try? modelContext.fetch(
            FetchDescriptor<FlowHistory>(predicate: #Predicate { $0.userID == oldID })
        )) ?? []
        history.forEach { $0.userID = stableID }
        user.userID = stableID
        do {
            try modelContext.save()
        } catch {
            print("[AuthService] Could not update local user ID: \(error)")
        }
    }

    private func clearLocalUsers() {
        guard let users = try? modelContext.fetch(FetchDescriptor<User>()) else { return }
        users.forEach { modelContext.delete($0) }
    }

    func normalizedPhoneNumber(from phoneNumber: String) throws -> String {
        try normalizedE164PhoneNumber(from: phoneNumber)
    }

    private func normalizedE164PhoneNumber(from phoneNumber: String) throws -> String {
        let trimmed = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("+") {
            let digits = trimmed.dropFirst().filter(\.isNumber)
            guard (10...15).contains(digits.count) else {
                throw AuthError.invalidPhoneNumberFormat
            }
            return "+" + String(digits)
        }

        let digits = trimmed.filter(\.isNumber)

        if digits.count == 10 {
            return "+1" + digits
        }

        if digits.count == 11, digits.first == "1" {
            return "+" + digits
        }

        throw AuthError.invalidPhoneNumberFormat
    }
}

// MARK: - Errors

enum AuthError: LocalizedError {
    case unexpectedResponse
    case notAuthenticated
    case invalidPhoneNumberFormat

    var errorDescription: String? {
        switch self {
        case .unexpectedResponse: return "An unexpected response was received. Please try again."
        case .notAuthenticated: return "You must be signed in to complete this action."
        case .invalidPhoneNumberFormat: return "Enter a valid phone number in the format +15551234567 or a 10-digit US number."
        }
    }
}

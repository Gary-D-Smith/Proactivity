//
//  ProfileView.swift
//  proactivity
//
//  Created by Gary Smith on 10/31/25.
//

import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(UserService.self) var userService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @State private var isEditing = false
    @State private var editingFirstName = ""
    @State private var editingLastName = ""
    @State private var editingPhoneNumber = ""
    @State private var firebaseStatusMessage: String?
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // User Name Row
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label("Name", systemImage: "person")
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        if isEditing {
                            VStack(spacing: 8) {
                                HStack {
                                    TextField("First Name", text: $editingFirstName)
                                        .textFieldStyle(.roundedBorder)
                                    TextField("Last Name", text: $editingLastName)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                        } else {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(userService.currentUser?.displayName ?? "Unknown User")
                                
                                if let fullName = userService.currentUser?.fullName,
                                   fullName != userService.currentUser?.displayName {
                                    Text(fullName)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    
                    Divider()
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                
                // User Details
                VStack(alignment: .leading, spacing: 16) {
                    // Phone Number
                    HStack {
                        Label("Phone", systemImage: "phone")
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        if isEditing {
                            TextField("Phone Number", text: $editingPhoneNumber)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.phonePad)
                        } else {
                            Text(userService.currentUser?.phoneNumber ?? "Not provided")
                                .foregroundStyle(userService.currentUser?.phoneNumber == nil ? .secondary : .primary)
                        }
                    }
                    
                    Divider()
                    
                    // Member Since
                    HStack {
                        Label("Member since", systemImage: "calendar")
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        if let dateJoined = userService.currentUser?.dateJoined {
                            Text(dateJoined, style: .date)
                        } else {
                            Text("Unknown")
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    Divider()
                    
                    // User ID (for debugging/support)
                    HStack {
                        Label("User ID", systemImage: "person.badge.key")
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        if let userID = userService.currentUser?.userID {
                            Text(userID.uuidString.prefix(8))
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.horizontal, 20)

                VStack(spacing: 10) {
                    Button("Re-register with Firebase") {
                        Task { await reregisterFirebaseUser() }
                    }
                    .buttonStyle(.borderedProminent)

                    if let message = firebaseStatusMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                }
                
                Spacer()
            }
            .navigationTitle(
                userService.currentUser?.firstName.map { "Hey there, \($0)!" } ?? "Profile"
            )
            
            
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if isEditing {
                        Button("Save") {
                            saveChanges()
                        }
                    } else {
                        Button("Edit") {
                            startEditing()
                        }
                    }
                }
                
                if isEditing {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            cancelEditing()
                        }
                    }
                }
            }
        }
    }
    
    private func startEditing() {
        editingFirstName = userService.currentUser?.firstName ?? ""
        editingLastName = userService.currentUser?.lastName ?? ""
        editingPhoneNumber = userService.currentUser?.phoneNumber ?? ""
        isEditing = true
    }
    
    private func saveChanges() {
        let firstName = editingFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastName = editingLastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let phoneNumber = editingPhoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        
        userService.updateUserName(
            firstName: firstName.isEmpty ? nil : firstName,
            lastName: lastName.isEmpty ? nil : lastName
        )
        
        userService.updatePhoneNumber(phoneNumber.isEmpty ? nil : phoneNumber)
        
        isEditing = false
    }
    
    private func cancelEditing() {
        isEditing = false
        editingFirstName = ""
        editingLastName = ""
        editingPhoneNumber = ""
    }

    @MainActor
    private func reregisterFirebaseUser() async {
        guard let firebaseService else {
            firebaseStatusMessage = "Firebase service not ready."
            return
        }

        guard let token = pushNotificationService?.fcmToken else {
            firebaseStatusMessage = "No FCM token yet. Try again after push permission is granted."
            return
        }

        do {
            try await firebaseService.registerUser(fcmToken: token)
            firebaseStatusMessage = "Firebase user re-registered."
        } catch {
            firebaseStatusMessage = "Failed to re-register: \(error.localizedDescription)"
        }
    }
}

#Preview {
    ProfileView()
        .environment(UserService(modelContext: ModelContext(try! ModelContainer(for: User.self))))
}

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
    @Environment(AuthService.self) private var authService
    @Environment(\.firebaseService) private var firebaseService
    @Environment(\.pushNotificationService) private var pushNotificationService
    @State private var isEditing = false
    @State private var editingFirstName = ""
    @State private var editingLastName = ""
    @State private var editingPhoneNumber = ""
    @State private var firebaseStatusMessage: String?
    @State private var isConfirmingDelete = false
    @State private var isDeletingAccount = false
    @State private var deleteErrorMessage: String?

    var body: some View {
        ZStack(alignment: .top) {
            parallaxBackground
                .frame(height: 600)
                .ignoresSafeArea(edges: .top)

            headerSection

            ScrollView {
                Color.clear.frame(height: 200)
                VStack(spacing: 0) {
                    dividerSection
                    contentSection
                }
            }
        }
        .background(Color(hex: "212121"))
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Parallax Background

    private var monogram: String {
        String(userService.currentUser?.firstName?.prefix(1) ?? "?").uppercased()
    }

    @ViewBuilder
    private var parallaxBackground: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color(hex: "0a0a0a")

                // Soft center glow
                Ellipse()
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 300, height: 300)
                    .blur(radius: 70)
                    .position(x: geo.size.width * 0.55, y: 180)

                // Large ghost monogram — top-left, partially clipped
                Text(monogram)
                    .font(.custom("Lexend-Regular", size: 220).weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.04))
                    .position(x: 40, y: 130)

                // Accent ring — top right, partially off screen
                Circle()
                    .strokeBorder(Color.brand.opacity(0.45), lineWidth: 10)
                    .frame(width: 90, height: 90)
                    .position(x: geo.size.width - 30, y: 10)

                // Red glow — right side lower
                Circle()
                    .fill(Color.brandGreen.opacity(0.25))
                    .frame(width: 100, height: 100)
                    .blur(radius: 20)
                    .position(x: geo.size.width - 100, y: 230)
            }
            .clipped()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: -10) {
            Text(userService.currentUser?.firstName ?? "your")
                .font(.custom("Lexend-Regular", size: 38).weight(.medium))
                .foregroundStyle(.white)
                .tracking(2)
            Text("profile")
                .font(.custom("Platypi-LightItalic", size: 28))
                .foregroundStyle(Color(hex: "6d6d6d"))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.bottom, 32)
    }

    // MARK: - Divider

    private var dividerSection: some View {
        Image("section-divider")
            .resizable()
            .scaledToFill()
            .frame(height: 80)
            .clipped()
    }

    // MARK: - Content

    private var contentSection: some View {
        VStack(spacing: 0) {
            pauseCard

            sectionLabel("PERSONAL", emoji: "👤")
            personalCard

            sectionLabel("ACCOUNT", emoji: "🔑")
            accountCard

            #if DEBUG
            sectionLabel("DEBUG", emoji: "⚙️")
            debugCard
            #endif
        }
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity)
        .background(Color(hex: "212121"))
    }

    private func sectionLabel(_ title: String, emoji: String) -> some View {
        Text(title)
            .font(.custom("Lexend-Regular", size: 12).weight(.semibold))
            .foregroundStyle(Color(hex: "6d6d6d"))
            .tracking(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 34)
            .padding(.top, 28)
            .padding(.bottom, 4)
    }

    // MARK: - Pause Card

    private var pauseCard: some View {
        let isPaused = userService.isPaused
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isPaused ? "Experiences paused" : "Experiences active")
                    .font(.custom("Lexend-Regular", size: 16).weight(.semibold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { !userService.isPaused },
                set: { userService.setPaused(!$0) }
            ))
            .labelsHidden()
            .tint(Color.brand)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color(hex: "2c2c2c"))
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(
                            isPaused ? Color.brandRed.opacity(0.5) : Color.clear,
                            lineWidth: 1
                        )
                )
        )
        .padding(.horizontal, 34)
        .padding(.top, 28)
        .animation(.easeInOut(duration: 0.2), value: isPaused)
    }

    // MARK: - Personal Card

    private var personalCard: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                if isEditing {
                    HStack(spacing: 10) {
                        ProfileTextField("First", text: $editingFirstName)
                        ProfileTextField("Last", text: $editingLastName)
                    }
                } else {
                    ProfileRow(
                        label: "Name",
                        value: userService.currentUser?.fullName ?? "Unknown"
                    )
                }

                Color(hex: "3e3e3e").frame(height: 1)

                if isEditing {
                    ProfileTextField("Phone number", text: $editingPhoneNumber)
                        .keyboardType(.phonePad)
                } else {
                    ProfileRow(
                        label: "Phone",
                        value: userService.currentUser?.phoneNumber ?? "Not set",
                        dimmed: userService.currentUser?.phoneNumber == nil
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)

            HStack(spacing: 10) {
                if isEditing {
                    Button("Cancel") { cancelEditing() }
                        .font(.custom("Lexend-Regular", size: 14))
                        .foregroundStyle(Color(hex: "6d6d6d"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: "373737"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button("Save") { saveChanges() }
                        .font(.custom("Lexend-Regular", size: 14).weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Button("Edit info") { startEditing() }
                        .font(.custom("Lexend-Regular", size: 14))
                        .foregroundStyle(Color(hex: "c0c0c0"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: "373737"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .animation(.easeInOut(duration: 0.2), value: isEditing)
        }
        .background(Color(hex: "2c2c2c"), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .padding(.horizontal, 34)
        .padding(.top, 12)
    }

    // MARK: - Account Card

    private var accountCard: some View {
        VStack(spacing: 14) {
            if let dateJoined = userService.currentUser?.dateJoined {
                ProfileRow(
                    label: "Member since",
                    value: dateJoined.formatted(date: .abbreviated, time: .omitted)
                )
                Color(hex: "3e3e3e").frame(height: 1)
            }

            ProfileRow(
                label: "User ID",
                value: userService.currentUser?.userID.uuidString.prefix(8).description ?? "—"
            )

            Color(hex: "3e3e3e").frame(height: 1)

            Button {
                try? authService.signOut()
            } label: {
                HStack {
                    Text("Sign out")
                        .font(.custom("Lexend-Regular", size: 15))
                        .foregroundStyle(Color.brandRed)
                    Spacer()
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.brandRed.opacity(0.7))
                }
            }
            .buttonStyle(.plain)

            Color(hex: "3e3e3e").frame(height: 1)

            Button {
                isConfirmingDelete = true
            } label: {
                HStack {
                    Text(isDeletingAccount ? "Deleting account…" : "Delete account")
                        .font(.custom("Lexend-Regular", size: 15))
                        .foregroundStyle(Color.brandRed)
                    Spacer()
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.brandRed.opacity(0.7))
                }
            }
            .buttonStyle(.plain)
            .disabled(isDeletingAccount)
        }
        .padding(20)
        .background(Color(hex: "2c2c2c"), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .padding(.horizontal, 34)
        .padding(.top, 12)
        .alert("Delete your account?", isPresented: $isConfirmingDelete) {
            Button("Delete account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your profile, results and photos. It can't be undone.")
        }
        .alert(
            "Couldn't delete your account",
            isPresented: Binding(
                get: { deleteErrorMessage != nil },
                set: { if !$0 { deleteErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage ?? "")
        }
    }

    private func deleteAccount() async {
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await authService.deleteAccount()
        } catch {
            print("Account deletion failed: \(error)")
            deleteErrorMessage = "Please check your connection and try again."
        }
    }

    // MARK: - Debug Card

    private var debugCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Task { await reregisterFirebaseUser() }
            } label: {
                HStack {
                    Text("Re-register with Firebase")
                        .font(.custom("Lexend-Regular", size: 15))
                        .foregroundStyle(Color(hex: "c0c0c0"))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.3))
                }
            }
            .buttonStyle(.plain)

            if let message = firebaseStatusMessage {
                Text(message)
                    .font(.custom("Lexend-Regular", size: 13))
                    .foregroundStyle(Color(hex: "6d6d6d"))
                    .padding(.top, 10)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "2c2c2c"), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .padding(.horizontal, 34)
        .padding(.top, 12)
    }

    // MARK: - Logic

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

// MARK: - ProfileRow

private struct ProfileRow: View {
    let label: String
    let value: String
    var dimmed: Bool = false

    var body: some View {
        HStack {
            Text(label)
                .font(.custom("Lexend-Regular", size: 14))
                .foregroundStyle(Color(hex: "6d6d6d"))
            Spacer()
            Text(value)
                .font(.custom("Lexend-Regular", size: 15))
                .foregroundStyle(dimmed ? Color(hex: "6d6d6d") : Color.white)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - ProfileTextField

private struct ProfileTextField: View {
    let placeholder: String
    @Binding var text: String

    init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.custom("Lexend-Regular", size: 15))
            .foregroundStyle(.white)
            .tint(Color.brand)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(hex: "3e3e3e"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

#Preview {
    ProfileView()
        .environment(UserService(modelContext: ModelContext(try! ModelContainer(for: User.self))))
}

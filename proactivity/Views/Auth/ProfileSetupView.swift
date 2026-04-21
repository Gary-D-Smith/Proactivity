//
//  ProfileSetupView.swift
//  proactivity
//

import SwiftUI
import FirebaseAuth

struct ProfileSetupView: View {
    @Environment(AuthService.self) private var authService

    @State private var fullName = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        ZStack {
            Color(hex: "F6F3EE").ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer().frame(height: 28)

                logoSection

                Spacer().frame(height: 30)

                onboardingList

                Spacer(minLength: 24)

                if let error = authService.errorMessage {
                    Text(error)
                        .font(.custom("Lexend-Regular", size: 13))
                        .foregroundStyle(Color.brandRed)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 16)
                }

                doneButton
                    .padding(.horizontal, 26)
                    .padding(.bottom, 18)
            }
        }
        .interactiveDismissDisabled(authService.isLoading)
        .onAppear {
            fullName = existingFullName
            isNameFocused = existingFullName.isEmpty
        }
    }

    private var logoSection: some View {
        Image("logo")
            .resizable()
            .scaledToFit()
            .frame(width: 62, height: 62)
    }

    private var onboardingList: some View {
        VStack(alignment: .leading, spacing: 22) {
            activeNameRow
            completedRow(text: usernamePreview)
            completedRow(text: formattedPhoneNumber)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 26)
    }

    private var activeNameRow: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "chevron.right")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color(hex: "B0ACA6"))
                .frame(width: 20)

            TextField("Enter your full name...", text: $fullName)
                .font(.custom("Lexend-Regular", size: 18).weight(.medium))
                .foregroundStyle(Color(hex: "171717"))
                .focused($isNameFocused)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .onSubmit {
                    if canSubmit {
                        Task { await submit() }
                    }
                }
        }
    }

    private func completedRow(text: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color(hex: "8B8680"))
                .frame(width: 20)

            Text(text)
                .font(.custom("Lexend-Regular", size: 18))
                .foregroundStyle(Color(hex: "8B8680"))
        }
    }

    private var doneButton: some View {
        Button {
            Task { await submit() }
        } label: {
            ZStack {
                if authService.isLoading {
                    ProgressView()
                        .tint(Color(hex: "8B8680"))
                } else {
                    Text("Done")
                        .font(.custom("Lexend-Regular", size: 18).weight(.semibold))
                        .foregroundStyle(canSubmit ? Color(hex: "5A5650") : Color(hex: "B9B3AC"))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Color.clear)
        }
        .disabled(!canSubmit || authService.isLoading)
    }

    private var existingFullName: String {
        let currentName = [
            Auth.auth().currentUser?.displayName,
            [Auth.auth().currentUser?.providerData.first?.displayName].compactMap { $0 }.first
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first(where: { !$0.isEmpty })

        return currentName ?? ""
    }

    private var usernamePreview: String {
        let fallback = phoneDigits.suffix(6)
        let base = fullName
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()

        if !base.isEmpty {
            return base
        }

        return fallback.isEmpty ? "newuser" : String(fallback)
    }

    private var formattedPhoneNumber: String {
        if let phone = Auth.auth().currentUser?.phoneNumber, !phone.isEmpty {
            return phone
        }

        return "Phone verified"
    }

    private var phoneDigits: String {
        formattedPhoneNumber.filter(\.isNumber)
    }

    private var canSubmit: Bool {
        !parsedName.firstName.isEmpty
    }

    private var parsedName: (firstName: String, lastName: String) {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        guard let first = parts.first else {
            return ("", "")
        }

        let last = parts.dropFirst().joined(separator: " ")
        return (first, last)
    }

    private func submit() async {
        authService.errorMessage = nil
        isNameFocused = false

        do {
            try await authService.saveProfile(
                firstName: parsedName.firstName,
                lastName: parsedName.lastName
            )
        } catch {
            authService.errorMessage = error.localizedDescription
        }
    }
}

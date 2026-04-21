//
//  PhoneEntryView.swift
//  proactivity
//

import SwiftUI

struct PhoneEntryView: View {
    @Environment(AuthService.self) private var authService
    @Environment(UserService.self) private var userService
    @Environment(\.dismiss) private var dismiss
    
    var onBack: (() -> Void)? = nil

    @State private var phoneNumber = ""
    @State private var smsCode = ""
    @State private var fullName = ""
    
    @State private var currentStep: AuthStep = .phone
    @State private var verificationID: String?
    @State private var isNewUser = false
    @State private var isProfileFinalized = false
    
    @FocusState private var focusedField: AuthStep?
    
    enum AuthStep {
        case phone
        case code
        case name
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "131313").ignoresSafeArea()
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded {
                        hideKeyboard()
                    })

                VStack(spacing: 0) {
                    // Editorial Logo at top
                    Image("logo-text")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 150, height: 28)
                        .opacity(0.4)
                        .padding(.top, 40)

                    Spacer().frame(height: 80)

                    // Conversational Form
                    VStack(alignment: .leading, spacing: 32) {
                        
                        // Step 1: Phone Number
                        stepRow(
                            isActive: currentStep == .phone,
                            isCompleted: currentStep == .code || currentStep == .name,
                            label: "Phone",
                            value: phoneNumber,
                            placeholder: "Enter phone number..."
                        ) {
                            Task { await sendPhoneCode() }
                        }

                        // Step 2: SMS Code
                        if currentStep == .code || currentStep == .name {
                            stepRow(
                                isActive: currentStep == .code,
                                isCompleted: currentStep == .name,
                                label: "Code",
                                value: smsCode,
                                placeholder: "Enter 6-digit code..."
                            ) {
                                Task { await verifyCode() }
                            }
                        }

                        // Step 3: Full Name (New Users Only)
                        if currentStep == .name {
                            stepRow(
                                isActive: !isProfileFinalized,
                                isCompleted: isProfileFinalized,
                                label: "Name",
                                value: fullName,
                                placeholder: "Enter your full name..."
                            ) {
                                Task { await finalizeProfile() }
                            }
                        }
                    }
                    .padding(.horizontal, 40)

                    Spacer()

                    // Error Message
                    if let error = authService.errorMessage {
                        Text(error)
                            .font(.custom("Lexend-Regular", size: 13))
                            .foregroundStyle(.red.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                            .padding(.bottom, 20)
                    }

                    // Keyboard Button
                    keyboardDoneButton
                }
            }
        }
        .gesture(
            DragGesture()
                .onEnded { value in
                    if value.startLocation.x < 50 && value.translation.width > 80 {
                        onBack?()
                    }
                }
        )
    }

    // MARK: - Components

    private func stepRow(
        isActive: Bool,
        isCompleted: Bool,
        label: String,
        value: String,
        placeholder: String,
        onCommit: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 16) {
            // Indicator
            ZStack {
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.brandGreen)
                } else if isActive {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 20, height: 20)
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 4) {
                if isCompleted {
                    Text(value)
                        .font(.custom("Lexend-Regular", size: 20))
                        .foregroundStyle(.white.opacity(0.5))
                } else {
                    TextField(placeholder, text: isActive ? (label == "Phone" ? $phoneNumber : (label == "Code" ? $smsCode : $fullName)) : .constant(value))
                        .font(.custom("Lexend-Regular", size: 20))
                        .foregroundStyle(.white)
                        .tint(Color.brand)
                        .keyboardType(label == "Code" ? .numberPad : (label == "Phone" ? .phonePad : .default))
                        .disabled(!isActive)
                        .onSubmit(onCommit)
                        .focused($focusedField, equals: label == "Phone" ? .phone : (label == "Code" ? .code : .name))
                }
            }
        }
    }

    private var keyboardDoneButton: some View {
        Button {
            hideKeyboard()
            if canProgress {
                switch currentStep {
                case .phone: Task { await sendPhoneCode() }
                case .code: Task { await verifyCode() }
                case .name: Task { await finalizeProfile() }
                }
            }
        } label: {
            let title: String = {
                switch currentStep {
                case .phone: return "Send Code"
                case .code: return "Verify"
                case .name: return "Finish"
                }
            }()
            Text(title)
                .font(.custom("Lexend-Regular", size: 18).weight(.medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color.white.opacity(0.1))
                .clipShape(Capsule())
                .padding(.horizontal, 40)
                .padding(.bottom, 20)
        }
        .opacity(authService.isLoading ? 0.5 : 1.0)
        .disabled(authService.isLoading)
    }

    // MARK: - Logic

    private var canProgress: Bool {
        switch currentStep {
        case .phone: return phoneNumber.count >= 10
        case .code: return smsCode.count == 6
        case .name: return fullName.count > 2
        }
    }

    private func sendPhoneCode() async {
        guard canProgress else { return }
        do {
            let id = try await authService.sendSMSCode(phoneNumber: phoneNumber)
            verificationID = id
            withAnimation { 
                currentStep = .code 
                focusedField = .code
            }
        } catch {
            // Error handled by AuthService.errorMessage
        }
    }

    private func verifyCode() async {
        guard let id = verificationID, canProgress else { return }
        do {
            let isNew = try await authService.verifySMSCode(verificationID: id, code: smsCode)
            if isNew {
                withAnimation { 
                    self.isNewUser = true
                    currentStep = .name 
                    focusedField = .name
                }
            } else {
                // Existing user - refresh profile data and complete
                userService.refresh()
            }
        } catch {
            // Error handled by AuthService.errorMessage
        }
    }

    private func finalizeProfile() async {
        guard canProgress else { return }
        let components = fullName.components(separatedBy: " ")
        let first = components.first ?? ""
        let last = components.dropFirst().joined(separator: " ")
        
        do {
            withAnimation { isProfileFinalized = true }
            try await authService.saveProfile(firstName: first, lastName: last, phoneNumber: phoneNumber)
            userService.refresh()
            // Done!
        } catch {
            // Error handled by AuthService.errorMessage
        }
    }
}

extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

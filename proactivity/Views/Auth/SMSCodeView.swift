//
//  SMSCodeView.swift
//  proactivity
//

import SwiftUI

struct SMSCodeView: View {
    @Environment(AuthService.self) private var authService

    let verificationID: String
    let phoneNumber: String

    @State private var code = ""
    @State private var navigateToProfile = false
    @State private var resendCountdown = 30
    @State private var canResend = false

    var body: some View {
        ZStack {
            Color(hex: "212121").ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                headerSection

                Spacer().frame(height: 48)

                inputSection

                Spacer().frame(height: 24)

                if let error = authService.errorMessage {
                    Text(error)
                        .font(.custom("Lexend-Regular", size: 13))
                        .foregroundStyle(Color.brandRed)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }

                Spacer().frame(height: 16)

                verifyButton

                Spacer().frame(height: 20)

                resendButton

                Spacer()
            }
            .padding(.horizontal, 34)
        }
        .navigationBarBackButtonHidden(false)
        .fullScreenCover(isPresented: $navigateToProfile) {
            ProfileSetupView()
        }
        .task {
            startResendTimer()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("check your\nmessages")
                .font(.custom("Lexend-Regular", size: 34).weight(.medium))
                .foregroundStyle(.white)
                .tracking(1)
                .lineSpacing(2)
            Text("code sent to \(maskedPhone)")
                .font(.custom("Platypi-LightItalic", size: 18))
                .foregroundStyle(Color(hex: "6d6d6d"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Input

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("6-DIGIT CODE")
                .font(.custom("Lexend-Regular", size: 11).weight(.semibold))
                .foregroundStyle(Color(hex: "6d6d6d"))
                .tracking(2)

            TextField("000000", text: $code)
                .font(.custom("Lexend-Regular", size: 22).weight(.medium))
                .foregroundStyle(.white)
                .tint(Color.brand)
                .keyboardType(.numberPad)
                .tracking(8)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color(hex: "2c2c2c"), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .onChange(of: code) { _, newValue in
                    if newValue.count > 6 { code = String(newValue.prefix(6)) }
                }
        }
    }

    // MARK: - Verify Button

    private var verifyButton: some View {
        Button {
            Task { await verify() }
        } label: {
            ZStack {
                if authService.isLoading {
                    ProgressView().tint(.white)
                } else {
                    Text("Verify")
                        .font(.custom("Lexend-Regular", size: 16).weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(code.count == 6 ? Color.brand : Color(hex: "3e3e3e"))
            )
        }
        .disabled(code.count != 6 || authService.isLoading)
        .animation(.easeInOut(duration: 0.15), value: code.count == 6)
    }

    // MARK: - Resend Button

    private var resendButton: some View {
        Button {
            Task { await resend() }
        } label: {
            Text(canResend ? "Resend code" : "Resend in \(resendCountdown)s")
                .font(.custom("Lexend-Regular", size: 14))
                .foregroundStyle(canResend ? Color.brand : Color(hex: "4d4d4d"))
        }
        .disabled(!canResend || authService.isLoading)
    }

    // MARK: - Logic

    private var maskedPhone: String {
        let digits = phoneNumber.filter { $0.isNumber }
        guard digits.count >= 4 else { return phoneNumber }
        return "•••• \(digits.suffix(4))"
    }

    private func verify() async {
        authService.errorMessage = nil
        do {
            let isNewUser = try await authService.verifySMSCode(verificationID: verificationID, code: code)
            if isNewUser {
                navigateToProfile = true
            }
            // Existing user: AuthRootView observes isAuthenticated and switches to TabBar
        } catch {
            authService.errorMessage = error.localizedDescription
            code = ""
        }
    }

    private func resend() async {
        authService.errorMessage = nil
        do {
            _ = try await authService.sendSMSCode(phoneNumber: phoneNumber)
            resendCountdown = 30
            canResend = false
            startResendTimer()
        } catch {
            authService.errorMessage = error.localizedDescription
        }
    }

    private func startResendTimer() {
        Task {
            for i in stride(from: 30, through: 1, by: -1) {
                resendCountdown = i
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            canResend = true
        }
    }
}

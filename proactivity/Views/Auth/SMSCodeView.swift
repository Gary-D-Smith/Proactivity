//
//  SMSCodeView.swift
//  proactivity
//

import SwiftUI
import UIKit

// MARK: - OTP TextField (UIViewRepresentable)
// SwiftUI's TextField binding isn't always notified when UIKit's autofill
// mechanism pastes the OTP code directly into the underlying UITextField.
// This wrapper listens to textDidChangeNotification to keep the binding in sync.

struct OTPTextField: UIViewRepresentable {
    @Binding var text: String
    var onCommit: (() -> Void)?

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .numberPad
        field.textContentType = .oneTimeCode
        field.textAlignment = .center
        field.textColor = .white
        field.tintColor = UIColor(Color.brand)
        field.font = UIFont(name: "Lexend-Regular", size: 22)?.withWeight(.medium)
            ?? UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .medium)
        field.attributedPlaceholder = NSAttributedString(
            string: "000000",
            attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.25)]
        )
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.textChanged(_:)),
            name: UITextField.textDidChangeNotification,
            object: field
        )
        field.becomeFirstResponder()
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        // Don't overwrite text while the field is active — autofill sets text
        // directly on the UITextField, and a synchronous SwiftUI re-render can
        // race and reset it to the old binding value before the state settles.
        if !uiView.isFirstResponder && uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onCommit: onCommit)
    }

    class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String
        var onCommit: (() -> Void)?

        init(text: Binding<String>, onCommit: (() -> Void)?) {
            _text = text
            self.onCommit = onCommit
        }

        @objc func textChanged(_ sender: Any) {
            let field: UITextField
            if let tf = sender as? UITextField {
                field = tf
            } else if let note = sender as? Notification, let tf = note.object as? UITextField {
                field = tf
            } else { return }

            let filtered = (field.text ?? "").filter(\.isNumber)
            let capped = String(filtered.prefix(6))
            if text != capped { text = capped }
            if field.text != capped { field.text = capped }
            if capped.count == 6 { onCommit?() }
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let current = textField.text ?? ""
            guard let swiftRange = Range(range, in: current) else { return true }
            let proposed = current.replacingCharacters(in: swiftRange, with: string).filter(\.isNumber)
            return proposed.count <= 6
        }
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

// MARK: - SMSCodeView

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

            OTPTextField(text: $code) {
                Task { await verify() }
            }
            .frame(height: 52)
            .padding(.horizontal, 16)
            .background(Color(hex: "2c2c2c"), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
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

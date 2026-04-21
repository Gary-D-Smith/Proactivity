//
//  AuthRootView.swift
//  proactivity
//

import SwiftUI

struct AuthRootView: View {
    @Environment(AuthService.self) private var authService
    @State private var hasSeenOnboarding = false

    var body: some View {
        ZStack {
            if authService.isAuthenticated {
                TabBar(initialTab: hasSeenOnboarding ? .explore : .home)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 1.05)),
                        removal: .opacity
                    ))
                    .zIndex(1)
            } else {
                Group {
                    // Onboarding
                    OnboardingView {
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) {
                            hasSeenOnboarding = true
                        }
                    }
                    .offset(x: hasSeenOnboarding ? -500 : 0)
                    .opacity(hasSeenOnboarding ? 0 : 1)
                    
                    // Login Flow
                    if hasSeenOnboarding {
                        PhoneEntryView(onBack: {
                            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) {
                                hasSeenOnboarding = false
                            }
                        })
                        .transition(.move(edge: .trailing))
                    }
                }
                .transition(.opacity)
                .zIndex(0)
            }
        }
        .ignoresSafeArea()
    }
}

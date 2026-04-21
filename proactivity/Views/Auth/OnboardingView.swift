//
//  OnboardingView.swift
//  proactivity
//

import SwiftUI

struct OnboardingView: View {
    @State private var currentStep = 1
    @State private var rotation: Double = 0
    var onComplete: () -> Void

    var body: some View {
        ZStack {
            Color(hex: "131313").ignoresSafeArea()

            // MARK: - Shapes (Very Back)
            if currentStep == 1 {
                backgroundShapes
                    .zIndex(0)
                    .onAppear {
                        withAnimation(.linear(duration: 80).repeatForever(autoreverses: false)) {
                            rotation = 360
                        }
                    }
            }

            // MARK: - Content
            ZStack {
                stepOne
                    .offset(x: currentStep == 1 ? 0 : -400)
                    .opacity(currentStep == 1 ? 1 : 0)
                
                stepTwo
                    .offset(x: currentStep == 2 ? 0 : 400)
                    .opacity(currentStep == 2 ? 1 : 0)
            }
            .zIndex(1)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: currentStep)
        .gesture(
            DragGesture()
                .onEnded { value in
                    // Detect swipe from left edge (back)
                    if value.startLocation.x < 50 && value.translation.width > 80 {
                        if currentStep > 1 {
                            currentStep -= 1
                        }
                    }
                }
        )
    }

    // MARK: - Background Shapes
    private var backgroundShapes: some View {
        GeometryReader { geo in
            ZStack {
                // Blue Blob (Top Left)
                Image("shape-3")
                    .renderingMode(.original)
                    .resizable()
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 400)
                    .rotationEffect(.degrees(rotation * 0.5)) // Slower rotation
                    .position(x: 100, y: 80)

                // Red Blob (Mid Left)
                Image("shape-2")
                    .renderingMode(.original)
                    .resizable()
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 140)
                    .rotationEffect(.degrees(-rotation * 0.8)) // Reverse rotation
                    .position(x: 0, y: 550)

                // Lime Blob (Bottom Right)
                Image("shape-1-variant")
                    .renderingMode(.original)
                    .resizable()
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 200)
                    .rotationEffect(.degrees(rotation))
                    .position(x: geo.size.width, y: geo.size.height - 270)
            }
            .drawingGroup() // Helps with rendering vector assets sharply
        }
        .ignoresSafeArea()
    }

    // MARK: - Step 1: Splash/Logo
    private var stepOne: some View {
        VStack(spacing: 0) {
            Spacer()

            // Logo (Perfectly Centered, then nudged down)
            Image("logo-text")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 293, height: 53)
                .padding(.top, 40)
            
            Spacer()

            VStack(spacing: 16) {
                // Button
                Button {
                    currentStep = 2
                } label: {
                    Text("Let’s go !")
                        .font(.custom("Lexend-Regular", size: 25).weight(.regular))
                        .italic()
                        .foregroundStyle(.white)
                        .frame(width: 275, height: 60)
                        .background(Color(hex: "2c2c2c"))
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                }

                Button {
                    onComplete()
                } label: {
                    Text("I already have an account")
                        .font(.custom("Lexend-Regular", size: 14))
                        .foregroundStyle(Color(hex: "B1B1B1"))
                        .underline()
                }
            }
            .padding(.bottom, 50)
        }
    }

    // MARK: - Step 2: Welcome Text
    private var stepTwo: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 100)

            Image("logo-text")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 150, height: 28)
                .opacity(0.4)

            Spacer()

            VStack(spacing: 16) {
                    Text("Ready to")
                        .font(.custom("Lexend-Regular", size: 24).weight(.medium))
                        .italic()
                        .foregroundStyle(Color(hex: "B1B1B1"))

                    VStack(spacing: -8) {
                        Text("experience")
                        Text("something")
                    }
                    .font(.custom("Platypi-LightItalic", size: 44))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 4)

                    Text("again?")
                        .font(.custom("Lexend-Regular", size: 24).weight(.medium))
                        .italic()
                        .foregroundStyle(Color(hex: "B1B1B1"))
            }
            .offset(y: -20)

            Spacer()

            // Button
            Button {
                onComplete()
            } label: {
                Image(systemName: "arrow.right")
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 275, height: 60)
                    .background(Color.white.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 15))
            }
            .padding(.bottom, 60)
        }
    }
}

#Preview {
    OnboardingView(onComplete: {})
}

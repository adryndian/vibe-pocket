//  AuthView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Subsequent-launch unlock screen. Prefers biometric, falls back to PIN, with
//  master password available as a last resort. See PRD §7.1.

import SwiftUI
import LocalAuthentication

struct AuthView: View {

    @Environment(AuthService.self) private var auth

    @State private var pinDigits: String = ""
    @State private var errorMessage: String?
    @State private var isAttemptingBiometric = false
    @State private var showingMasterPasswordSheet = false
    @State private var shakeTrigger: Int = 0

    /// Whether the device has a usable biometric stored vault key.
    private var hasBiometric: Bool { auth.canUseBiometric() }

    private var biometricLabel: String {
        switch auth.biometryType {
        case .faceID:  return "Unlock with Face ID"
        case .touchID: return "Unlock with Touch ID"
        case .opticID: return "Unlock with Optic ID"
        default:       return "Unlock with biometric"
        }
    }

    private var biometricSymbol: String {
        switch auth.biometryType {
        case .faceID:  return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default:       return "lock.shield"
        }
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                if hasBiometric { biometricSection }
                pinSection
                fallbackSection
                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .padding(.vertical, 32)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.vpWindowBackground)
        .sheet(isPresented: $showingMasterPasswordSheet) {
            MasterPasswordView(allowPINFallback: true)
        }
        .task {
            // Auto-trigger biometric on first appearance for a smooth UX.
            if hasBiometric { await attemptBiometric() }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)
            Text("Vibe Pocket")
                .font(.title.bold())
            Text("Locked")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Biometric

    private var biometricSection: some View {
        Button {
            Task { await attemptBiometric() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: biometricSymbol)
                    .font(.title2)
                Text(biometricLabel)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .padding(.horizontal, 24)
        .disabled(isAttemptingBiometric)
    }

    // MARK: - PIN

    private var pinSection: some View {
        VStack(spacing: 16) {
            Text("Enter PIN")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                ForEach(0..<6, id: \.self) { idx in
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1.2)
                        .background(
                            Circle().fill(
                                idx < pinDigits.count ? Color.primary : Color.clear
                            )
                        )
                        .frame(width: 14, height: 14)
                }
            }
            .modifier(ShakeEffect(animatableData: CGFloat(shakeTrigger)))

            keypad
                .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private var keypad: some View {
        let buttons: [[KeypadButton]] = [
            [.digit("1"), .digit("2"), .digit("3")],
            [.digit("4"), .digit("5"), .digit("6")],
            [.digit("7"), .digit("8"), .digit("9")],
            [.spacer,    .digit("0"), .backspace],
        ]
        VStack(spacing: 10) {
            ForEach(0..<buttons.count, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { col in
                        keypadButton(buttons[row][col])
                    }
                }
            }
        }
    }

    private enum KeypadButton {
        case digit(String)
        case backspace
        case spacer
    }

    @ViewBuilder
    private func keypadButton(_ btn: KeypadButton) -> some View {
        switch btn {
        case .digit(let d):
            Button { handleDigit(d) } label: {
                Text(d)
                    .font(.title)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(KeyEquivalent(d.first ?? "0"), modifiers: [])

        case .backspace:
            Button { handleBackspace() } label: {
                Image(systemName: "delete.left")
                    .font(.title2)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(pinDigits.isEmpty)

        case .spacer:
            Color.clear.frame(maxWidth: .infinity, minHeight: 56)
        }
    }

    // MARK: - Fallback links

    private var fallbackSection: some View {
        VStack(spacing: 8) {
            if hasBiometric {
                Button("Use PIN instead") { /* PIN is already shown */ }
                    .buttonStyle(.borderless)
                    .opacity(0)  // placeholder, PIN is always visible
            }
            Button("Use Master Password") {
                showingMasterPasswordSheet = true
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: - Actions

    private func handleDigit(_ digit: String) {
        guard pinDigits.count < 6 else { return }
        pinDigits.append(digit)
        if pinDigits.count == 6 {
            attemptPINUnlock()
        }
    }

    private func handleBackspace() {
        if !pinDigits.isEmpty { pinDigits.removeLast() }
    }

    private func attemptPINUnlock() {
        errorMessage = nil
        do {
            try auth.unlock(withPIN: pinDigits)
            pinDigits = ""
        } catch {
            errorMessage = error.localizedDescription
            pinDigits = ""
            withAnimation(.default) { shakeTrigger += 1 }
        }
    }

    private func attemptBiometric() async {
        guard !isAttemptingBiometric else { return }
        isAttemptingBiometric = true
        defer { isAttemptingBiometric = false }
        errorMessage = nil
        do {
            try await auth.unlockWithBiometric()
        } catch let err as AuthError {
            switch err {
            case .biometricFailed:
                // User cancelled — don't show a noisy error.
                break
            default:
                errorMessage = err.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Shake animation

private struct ShakeEffect: GeometryEffect {
    var amount: CGFloat = 10
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = amount * sin(animatableData * .pi * shakesPerUnit)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

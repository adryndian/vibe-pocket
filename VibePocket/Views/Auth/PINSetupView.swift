//  PINSetupView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  First-launch onboarding: choose master password, confirm, set 6-digit PIN,
//  optionally enable biometric. See PRD §7.1.

import SwiftUI
import LocalAuthentication

struct PINSetupView: View {

    @Environment(AuthService.self) private var auth

    @State private var step: Step = .masterPassword
    @State private var masterPassword: String = ""
    @State private var masterPasswordConfirm: String = ""
    @State private var pin: String = ""
    @State private var pinConfirm: String = ""
    @State private var enableBiometric: Bool = true
    @State private var errorMessage: String?

    enum Step: Int { case masterPassword, pin, biometric }

    var body: some View {
        VStack(spacing: 24) {
            header

            Group {
                switch step {
                case .masterPassword: masterPasswordStep
                case .pin:            pinStep
                case .biometric:      biometricStep
                }
            }
            .padding(24)
            .frame(maxWidth: 480)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.vpWindowBackground)
    }

    // MARK: Steps

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)
            Text("Welcome to Vibe Pocket")
                .font(.title.bold())
            Text("Let's set up your encrypted vault.")
                .foregroundStyle(.secondary)
        }
    }

    private var masterPasswordStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("1 / 3", "Master Password",
                      subtitle: "Used to encrypt all your secrets. Minimum 8 characters. There is no recovery if you forget this.")

            SecureField("Master password", text: $masterPassword)
                .textFieldStyle(.roundedBorder)
            SecureField("Confirm master password", text: $masterPasswordConfirm)
                .textFieldStyle(.roundedBorder)

            Button("Continue") { advanceFromMasterPassword() }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
                .disabled(masterPassword.count < 8 || masterPassword != masterPasswordConfirm)
        }
    }

    private var pinStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("2 / 3", "6-digit PIN",
                      subtitle: "A fast way to unlock the app on every launch. After 5 wrong tries you'll be locked out for 30 minutes and need your master password.")

            SecureField("PIN (6 digits)", text: $pin)
                .textFieldStyle(.roundedBorder)
                .onChange(of: pin) { _, newValue in
                    pin = String(newValue.filter(\.isNumber).prefix(6))
                }
            SecureField("Confirm PIN", text: $pinConfirm)
                .textFieldStyle(.roundedBorder)
                .onChange(of: pinConfirm) { _, newValue in
                    pinConfirm = String(newValue.filter(\.isNumber).prefix(6))
                }

            HStack {
                Button("Back") { step = .masterPassword }
                    .buttonStyle(.bordered)
                Button("Continue") { advanceFromPIN() }
                    .buttonStyle(.borderedProminent)
                    .disabled(pin.count != 6 || pin != pinConfirm)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var biometricStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("3 / 3", "Biometric Unlock",
                      subtitle: biometricSubtitle + "\n\nThis is the recommended way to unlock — fastest and most convenient. You can always fall back to PIN or master password.")

            Toggle(biometricToggleLabel, isOn: $enableBiometric)
                .toggleStyle(.switch)
                .disabled(auth.biometryType == .none)

            HStack {
                Button("Back") { step = .pin }
                    .buttonStyle(.bordered)
                Button("Finish Setup") { finalize() }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Helpers

    private func advanceFromMasterPassword() {
        errorMessage = nil
        guard masterPassword.count >= 8 else {
            errorMessage = "Password must be at least 8 characters."
            return
        }
        guard masterPassword == masterPasswordConfirm else {
            errorMessage = "Passwords do not match."
            return
        }
        step = .pin
    }

    private func advanceFromPIN() {
        errorMessage = nil
        guard pin.count == 6, pin == pinConfirm else {
            errorMessage = "PIN must be 6 digits and match confirmation."
            return
        }
        step = .biometric
    }

    private func finalize() {
        errorMessage = nil
        do {
            let result = try auth.setupVault(
                masterPassword: masterPassword,
                pin: pin,
                enableBiometric: enableBiometric && auth.biometryType != .none
            )
            // Setup succeeded — show a non-blocking notice if biometric was
            // requested but couldn't be enabled (e.g. unsigned bundle).
            if !result.biometricEnabled, enableBiometric,
               let reason = result.biometricSkippedReason {
                // The view will get torn down once auth.state flips to .unlocked,
                // so just log this — it's not actionable from this screen.
                print("[VibePocket] Biometric skipped: \(reason)")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var biometricSubtitle: String {
        switch auth.biometryType {
        case .faceID:  return "Use Face ID to unlock without typing your password every time."
        case .touchID: return "Use Touch ID to unlock without typing your password every time."
        case .opticID: return "Use Optic ID to unlock without typing your password every time."
        case .none:    return "Biometric is unavailable on this device. You can still use PIN and master password."
        @unknown default: return "Use biometric authentication to unlock quickly."
        }
    }

    private var biometricToggleLabel: String {
        switch auth.biometryType {
        case .faceID:  return "Enable Face ID"
        case .touchID: return "Enable Touch ID"
        case .opticID: return "Enable Optic ID"
        default:       return "Enable biometric (unavailable)"
        }
    }

    private func stepTitle(_ index: String, _ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(index)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title2.bold())
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}



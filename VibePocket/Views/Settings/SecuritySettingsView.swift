//  SecuritySettingsView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

enum AutoLockTimer: Int, CaseIterable, Identifiable {
    case immediate = 0
    case oneMinute = 1
    case fiveMinutes = 5
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case never = -1

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .immediate:        return "Immediately (on background)"
        case .oneMinute:        return "After 1 minute"
        case .fiveMinutes:      return "After 5 minutes"
        case .fifteenMinutes:   return "After 15 minutes"
        case .thirtyMinutes:    return "After 30 minutes"
        case .never:            return "Never (not recommended)"
        }
    }
}

struct SecuritySettingsView: View {

    @Environment(AuthService.self) private var auth
    @AppStorage("autoLockTimer") private var autoLockRaw: Int = AutoLockTimer.oneMinute.rawValue

    @State private var biometricEnabled: Bool = false
    @State private var biometricError: String?
    @State private var showingChangePassword = false
    @State private var showingChangePIN = false
    @State private var showingResetConfirm = false

    var body: some View {
        Form {
            Section("Lock") {
                Picker("Auto-lock", selection: Binding(
                    get: { AutoLockTimer(rawValue: autoLockRaw) ?? .oneMinute },
                    set: { autoLockRaw = $0.rawValue }
                )) {
                    ForEach(AutoLockTimer.allCases) { timer in
                        Text(timer.label).tag(timer)
                    }
                }
            }

            Section {
                Toggle("Enable biometric unlock", isOn: $biometricEnabled)
                    .disabled(auth.biometryType == .none)
                    .onChange(of: biometricEnabled) { _, newValue in
                        toggleBiometric(newValue)
                    }
                if let biometricError {
                    Text(biometricError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Biometric")
            } footer: {
                Text(biometricFooter)
            }

            Section("Credentials") {
                Button("Change Master Password") { showingChangePassword = true }
                Button("Change PIN") { showingChangePIN = true }
            }

            Section {
                Button("Reset Vault", role: .destructive) {
                    showingResetConfirm = true
                }
            } footer: {
                Text("Reset will delete all stored credentials and encrypted data. This cannot be undone.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Security")
        .onAppear { biometricEnabled = auth.biometricEnabled }
        .onChange(of: auth.state) { _, _ in
            biometricEnabled = auth.biometricEnabled
        }
        .confirmationDialog(
            "Reset everything?",
            isPresented: $showingResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Reset Vault", role: .destructive) {
                try? auth.resetVault()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("All data and credentials will be permanently deleted.")
        }
        .alert("Not yet available", isPresented: $showingChangePassword) {
            Button("OK") { }
        } message: {
            Text("Changing master password is planned for v1.1. For v1.0, you can export your data, reset the vault, and import again with a new password.")
        }
        .alert("Not yet available", isPresented: $showingChangePIN) {
            Button("OK") { }
        } message: {
            Text("Changing PIN is planned for v1.1.")
        }
    }

    // MARK: - Helpers

    private var biometricFooter: String {
        switch auth.biometryType {
        case .none:
            return "Your device doesn't have a biometric sensor. Use PIN or master password."
        default:
            return "When enabled, you can unlock the app without typing your password. The vault key is stored in Keychain protected by Face ID / Touch ID. Disabling re-enables only after entering your master password."
        }
    }

    private func toggleBiometric(_ newValue: Bool) {
        biometricError = nil
        do {
            if newValue {
                try auth.enableBiometric()
            } else {
                try auth.disableBiometric()
            }
        } catch {
            biometricError = error.localizedDescription
            // Revert UI to match storage.
            biometricEnabled = auth.biometricEnabled
        }
    }
}

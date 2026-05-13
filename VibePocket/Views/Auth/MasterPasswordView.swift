//  MasterPasswordView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Master password fallback unlock screen.

import SwiftUI

struct MasterPasswordView: View {

    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var password: String = ""
    @State private var errorMessage: String?
    @State private var isWorking = false

    /// Whether this screen is shown as a sheet (offers a "Use PIN" back button).
    var allowPINFallback: Bool = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.shield.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)

            VStack(spacing: 4) {
                Text("Vibe Pocket")
                    .font(.title.bold())
                Text("Enter your master password to unlock.")
                    .foregroundStyle(.secondary)
            }

            SecureField("Master password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
                .onSubmit(unlock)

            Button(action: unlock) {
                if isWorking {
                    ProgressView()
                } else {
                    Text("Unlock")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(password.isEmpty || isWorking)

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            if allowPINFallback {
                Button("Use PIN instead") { dismiss() }
                    .buttonStyle(.borderless)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.vpWindowBackground)
    }

    private func unlock() {
        guard !password.isEmpty else { return }
        errorMessage = nil
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false; password = "" }
            do {
                try auth.unlock(withMasterPassword: password)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

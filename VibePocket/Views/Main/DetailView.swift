//  DetailView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Detail panel for a selected APIKey. Shows masked value with reveal + copy,
//  and an expandable "More Details" section (PRD §8.2 / §8.3).

import SwiftUI
import SwiftData

struct DetailView: View {

    @Bindable var key: APIKey

    @Environment(\.modelContext) private var modelContext
    @Environment(AuthService.self) private var auth

    private let encryption = EncryptionService()

    @State private var decryptedValue: String = ""
    @State private var decryptError: String?
    @State private var showingEdit = false
    @State private var showingDeleteConfirm = false
    @State private var showingCopiedToast = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                VStack(alignment: .leading, spacing: 8) {
                    Text("Name")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(key.name)
                        .font(.title3)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 8))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Value")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let decryptError {
                        Text(decryptError)
                            .font(.callout)
                            .foregroundStyle(.red)
                    } else {
                        MaskedValueField(plaintext: decryptedValue) {
                            withAnimation { showingCopiedToast = true }
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                withAnimation { showingCopiedToast = false }
                            }
                        }
                    }
                }

                ExpandableSection("More Details", initiallyExpanded: false) {
                    detailRow("Environment") {
                        EnvironmentBadge(environment: key.environment)
                    }
                    if let provider = key.provider, !provider.isEmpty {
                        detailRow("Provider") {
                            Text(provider).textSelection(.enabled)
                        }
                    }
                    if let email = key.accountEmail, !email.isEmpty {
                        detailRow("Account") {
                            Text(email)
                                .textSelection(.enabled)
                                .foregroundStyle(.tint)
                        }
                    }
                    if let desc = key.keyDescription, !desc.isEmpty {
                        detailRow("Description") {
                            Text(desc).textSelection(.enabled)
                        }
                    }
                    if let url = key.serviceURL, !url.isEmpty {
                        detailRow("URL") {
                            Text(url)
                                .textSelection(.enabled)
                                .foregroundStyle(.tint)
                        }
                    }
                    if let expires = key.expiresAt {
                        detailRow("Expires At") {
                            HStack(spacing: 8) {
                                Text(expires.formatted(date: .abbreviated, time: .omitted))
                                ExpiryBadge(key: key)
                            }
                        }
                    }
                    detailRow("Created") {
                        Text(key.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                    detailRow("Updated") {
                        Text(key.updatedAt.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)

                HStack {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label("Delete Key", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button {
                        showingEdit = true
                    } label: {
                        Label("Edit Key", systemImage: "pencil")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
        }
        .navigationTitle(key.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .overlay(alignment: .top) {
            if showingCopiedToast {
                Label("Copied — clipboard clears in 60s", systemImage: "checkmark.circle.fill")
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: key.id) { _, _ in decrypt() }
        .task { decrypt() }
        .sheet(isPresented: $showingEdit) {
            KeyFormView(project: key.project, editing: key)
        }
        .confirmationDialog(
            "Delete \"\(key.name)\"?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will permanently delete the key. This cannot be undone.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                if let project = key.project {
                    HStack(spacing: 6) {
                        Image(systemName: project.sfSymbol)
                            .foregroundStyle(Color(hex: project.colorHex))
                        Text(project.name).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text(key.name).font(.headline)
                Spacer()
                EnvironmentBadge(environment: key.environment)
                ExpiryBadge(key: key)
            }
            if let provider = key.provider, !provider.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .foregroundStyle(.secondary)
                    Text(provider).font(.subheadline).foregroundStyle(.secondary)
                    if let email = key.accountEmail, !email.isEmpty {
                        Text("•").foregroundStyle(.tertiary)
                        Text(email).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } else if let email = key.accountEmail, !email.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "envelope")
                        .foregroundStyle(.secondary)
                    Text(email).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func detailRow<Content: View>(
        _ label: String,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .frame(width: 110, alignment: .leading)
                .foregroundStyle(.secondary)
                .font(.callout)
            content()
            Spacer()
        }
    }

    // MARK: - Crypto

    private func decrypt() {
        decryptError = nil
        decryptedValue = ""
        guard let vaultKey = auth.vaultKey else {
            decryptError = "Vault is locked."
            return
        }
        let sealed = SealedValue(
            ciphertext: key.encryptedValue,
            nonce: key.nonce,
            tag: key.tag
        )
        do {
            decryptedValue = try encryption.decrypt(sealed, using: vaultKey)
        } catch {
            decryptError = error.localizedDescription
        }
    }

    private func delete() {
        modelContext.delete(key)
        try? modelContext.save()
    }
}

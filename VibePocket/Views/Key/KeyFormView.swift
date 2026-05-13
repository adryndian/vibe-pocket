//  KeyFormView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI
import SwiftData

struct KeyFormView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthService.self) private var auth

    /// Where to attach a newly created key.
    var project: Project?
    /// `nil` → create mode. Non-nil → edit mode.
    var editing: APIKey?

    private let encryption = EncryptionService()

    @State private var name: String = ""
    @State private var provider: String = ""
    @State private var accountEmail: String = ""
    @State private var value: String = ""
    @State private var environment: KeyEnvironment = .dev
    @State private var customEnvironmentLabel: String = ""
    @State private var keyDescription: String = ""
    @State private var serviceURL: String = ""
    @State private var hasExpiry: Bool = false
    @State private var expiresAt: Date = .now.addingTimeInterval(60 * 60 * 24 * 30)
    @State private var errorMessage: String?

    private var isEditing: Bool { editing != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Production Secret Key", text: $name)
                } header: {
                    Text("Name")
                } footer: {
                    Text("Short label that identifies this key in the sidebar.")
                }

                Section {
                    TextField("e.g. Stripe, AWS, OpenAI", text: $provider)
                    TextField("Account email (optional)", text: $accountEmail)
                        .noAutocapitalization()
                        #if os(macOS)
                        // macOS TextField doesn't have a keyboardType but does
                        // honor textContentType for autofill hints.
                        .textContentType(.emailAddress)
                        #else
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        #endif
                } header: {
                    Text("Provider")
                } footer: {
                    Text("Which service this key belongs to and which account it's tied to. Both are optional but helpful when you have many keys.")
                }

                Section {
                    SecureField("Paste your secret here", text: $value)
                        .noAutocapitalization()
                    if isEditing {
                        Text("Leave blank to keep the existing value.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Value")
                }

                Section {
                    Picker("Environment", selection: $environment) {
                        ForEach(KeyEnvironment.allCases) { env in
                            Text(env.displayName).tag(env)
                        }
                    }
                    .pickerStyle(.segmented)

                    if environment == .custom {
                        TextField("Custom label (e.g. qa, preview, edge)",
                                  text: $customEnvironmentLabel)
                            .noAutocapitalization()
                    }
                } header: {
                    Text("Environment")
                } footer: {
                    if environment == .custom {
                        Text("Shown on the badge instead of \"custom\". Leave blank to fall back to the default label.")
                    }
                }

                Section {
                    ExpandableSection("More Details", initiallyExpanded: isEditing) {
                        TextField("Description", text: $keyDescription, axis: .vertical)
                            .lineLimit(2...4)
                        TextField("Service URL (optional)", text: $serviceURL)
                            .noAutocapitalization()
                        Toggle("Has expiry date", isOn: $hasExpiry)
                        if hasExpiry {
                            DatePicker("Expires at", selection: $expiresAt, displayedComponents: [.date])
                        }
                    }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isEditing ? "Edit Key" : "New Key")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Create", action: save)
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: hydrate)
        }
        .frame(minWidth: 480, minHeight: 540)
    }

    private var canSave: Bool {
        let nameOK = !name.trimmingCharacters(in: .whitespaces).isEmpty
        let valueOK = isEditing ? true : !value.isEmpty
        return nameOK && valueOK
    }

    private func hydrate() {
        guard let editing else { return }
        name = editing.name
        provider = editing.provider ?? ""
        accountEmail = editing.accountEmail ?? ""
        environment = editing.environment
        customEnvironmentLabel = editing.customEnvironmentLabel ?? ""
        keyDescription = editing.keyDescription ?? ""
        serviceURL = editing.serviceURL ?? ""
        if let exp = editing.expiresAt {
            hasExpiry = true
            expiresAt = exp
        }
    }

    private func save() {
        errorMessage = nil
        guard let key = auth.vaultKey else {
            errorMessage = "Vault is locked. Please unlock first."
            return
        }

        let trimmedProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = accountEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCustomLabel = customEnvironmentLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only persist the custom label when the user actually picked .custom.
        let resolvedCustomLabel = (environment == .custom && !trimmedCustomLabel.isEmpty)
            ? trimmedCustomLabel : nil

        do {
            if let editing {
                editing.name = name
                editing.provider = trimmedProvider.isEmpty ? nil : trimmedProvider
                editing.accountEmail = trimmedEmail.isEmpty ? nil : trimmedEmail
                editing.environment = environment
                editing.customEnvironmentLabel = resolvedCustomLabel
                editing.keyDescription = keyDescription.isEmpty ? nil : keyDescription
                editing.serviceURL = serviceURL.isEmpty ? nil : serviceURL
                editing.expiresAt = hasExpiry ? expiresAt : nil
                editing.updatedAt = .now
                if !value.isEmpty {
                    let sealed = try encryption.encrypt(value, using: key)
                    editing.encryptedValue = sealed.ciphertext
                    editing.nonce = sealed.nonce
                    editing.tag = sealed.tag
                }
            } else {
                let sealed = try encryption.encrypt(value, using: key)
                let newKey = APIKey(
                    name: name,
                    encryptedValue: sealed.ciphertext,
                    nonce: sealed.nonce,
                    tag: sealed.tag,
                    environment: environment,
                    provider: trimmedProvider.isEmpty ? nil : trimmedProvider,
                    accountEmail: trimmedEmail.isEmpty ? nil : trimmedEmail,
                    customEnvironmentLabel: resolvedCustomLabel,
                    keyDescription: keyDescription.isEmpty ? nil : keyDescription,
                    expiresAt: hasExpiry ? expiresAt : nil,
                    serviceURL: serviceURL.isEmpty ? nil : serviceURL,
                    sortOrder: nextSortOrder(),
                    project: project
                )
                modelContext.insert(newKey)
            }
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func nextSortOrder() -> Int {
        guard let project else { return 0 }
        return (project.keys.map(\.sortOrder).max() ?? -1) + 1
    }
}

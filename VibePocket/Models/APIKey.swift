//  APIKey.swift
//  Vibe Pocket — Licensed under the MIT License.

import Foundation
import SwiftData

/// A single API key / secret entry.
///
/// IMPORTANT: `value` is **never** stored in plaintext. We persist only the
/// AES-256-GCM ciphertext + nonce + tag. The decrypted plaintext lives only in
/// memory while the user has the value revealed (see `MaskedValueField`).
@Model
final class APIKey {
    @Attribute(.unique) var id: UUID

    /// Human-readable label, always visible (e.g. "Stripe Secret Key").
    var name: String

    /// AES-256-GCM ciphertext of the secret value.
    var encryptedValue: Data
    /// 12-byte GCM nonce, unique per entry.
    var nonce: Data
    /// 16-byte GCM authentication tag.
    var tag: Data

    /// Stored as `KeyEnvironment.rawValue`. SwiftData handles String enums fine,
    /// but we expose a typed accessor below for safety.
    private var environmentRaw: String

    var environment: KeyEnvironment {
        get { KeyEnvironment(rawValue: environmentRaw) ?? .custom }
        set { environmentRaw = newValue.rawValue }
    }

    /// Vendor / service name, e.g. "Stripe", "AWS", "OpenAI". Optional —
    /// useful for grouping or quickly identifying which provider a key
    /// belongs to without parsing the key name itself.
    var provider: String?

    /// Account email associated with this key (e.g. the developer account
    /// used to obtain it). Helpful when you have multiple accounts for the
    /// same provider.
    var accountEmail: String?

    /// User-defined label shown on the environment badge when `environment`
    /// is `.custom`. e.g. "qa", "preview", "edge". Ignored for the built-in
    /// dev / staging / prod cases. Optional — falls back to the literal
    /// string "custom" when nil.
    var customEnvironmentLabel: String?

    var keyDescription: String?
    var expiresAt: Date?
    var serviceURL: String?
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    var project: Project?

    init(
        id: UUID = UUID(),
        name: String,
        encryptedValue: Data,
        nonce: Data,
        tag: Data,
        environment: KeyEnvironment = .dev,
        provider: String? = nil,
        accountEmail: String? = nil,
        customEnvironmentLabel: String? = nil,
        keyDescription: String? = nil,
        expiresAt: Date? = nil,
        serviceURL: String? = nil,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        project: Project? = nil
    ) {
        self.id = id
        self.name = name
        self.encryptedValue = encryptedValue
        self.nonce = nonce
        self.tag = tag
        self.environmentRaw = environment.rawValue
        self.provider = provider
        self.accountEmail = accountEmail
        self.customEnvironmentLabel = customEnvironmentLabel
        self.keyDescription = keyDescription
        self.expiresAt = expiresAt
        self.serviceURL = serviceURL
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.project = project
    }

    /// Effective label to display on the environment badge — uses the
    /// user's custom string when `environment == .custom` and one is set,
    /// otherwise falls back to the enum's short label.
    var environmentDisplayLabel: String {
        if environment == .custom,
           let label = customEnvironmentLabel?.trimmingCharacters(in: .whitespaces),
           !label.isEmpty {
            return label
        }
        return environment.shortLabel
    }
}

// MARK: - Expiry helpers

extension APIKey {
    /// `nil` if no expiry set.
    var daysUntilExpiry: Int? {
        guard let expiresAt else { return nil }
        let comps = Calendar.current.dateComponents([.day], from: .now, to: expiresAt)
        return comps.day
    }

    /// `true` if expiry is in the past.
    var isExpired: Bool {
        guard let expiresAt else { return false }
        return expiresAt < .now
    }

    /// Severity level for the expiry badge (see PRD §8.3 / rules.md §I).
    enum ExpirySeverity { case none, warning, danger, expired }

    var expirySeverity: ExpirySeverity {
        guard let days = daysUntilExpiry else { return .none }
        if days < 0 { return .expired }
        if days < 7 { return .danger }
        if days < 30 { return .warning }
        return .none
    }
}

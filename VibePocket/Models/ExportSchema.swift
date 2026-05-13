//  ExportSchema.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Codable mirror of the persisted SwiftData model graph, used for `.vp` export
//  and import. See PRD §6.3 for the canonical JSON schema.

import Foundation

/// Top-level wrapper for a `.vp` export file.
struct ExportEnvelope: Codable, Sendable {
    var version: String                 // "1.0"
    var app: String                     // "Vibe Pocket"
    var exportedAt: Date
    var encrypted: Bool                 // always true for v1.0
    var algorithm: String               // "AES-256-GCM"
    var kdf: String                     // "PBKDF2-SHA256"
    var kdfIterations: Int              // 100_000
    var salt: Data                      // base64 in JSON via Codable Data strategy
    var projects: [ExportProject]

    enum CodingKeys: String, CodingKey {
        case version, app
        case exportedAt = "exported_at"
        case encrypted, algorithm, kdf
        case kdfIterations = "kdf_iterations"
        case salt, projects
    }
}

struct ExportProject: Codable, Sendable {
    var id: UUID
    var name: String
    var sfSymbol: String
    var colorHex: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var keys: [ExportKey]
    /// Snapshot of the parent profile so importers can recreate the same
    /// hierarchy. Optional for backward compatibility with `.vp` files
    /// produced before profiles existed.
    var profile: ExportProfile?
}

struct ExportProfile: Codable, Sendable, Hashable {
    var id: UUID
    var name: String
    var sfSymbol: String
    var colorHex: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
}

struct ExportKey: Codable, Sendable {
    var id: UUID
    var name: String
    var encryptedValue: Data
    var nonce: Data
    var tag: Data
    var environment: String        // KeyEnvironment.rawValue
    var provider: String?
    var accountEmail: String?
    var customEnvironmentLabel: String?
    var keyDescription: String?
    var expiresAt: Date?
    var serviceURL: String?
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
}

extension ExportEnvelope {
    static let currentVersion = "1.0"
    static let appIdentifier = "Vibe Pocket"
    static let algorithm = "AES-256-GCM"
    static let kdfName = "PBKDF2-SHA256"
    static let kdfIterations = 100_000
}

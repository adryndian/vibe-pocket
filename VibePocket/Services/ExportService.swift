//  ExportService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Reads SwiftData → `.vp` envelope and back. The envelope itself stores
//  per-entry ciphertext (already encrypted by `EncryptionService`), so the
//  export file is safe to share via AirDrop / email as long as the receiver
//  knows the master password.

import Foundation
import SwiftData

enum ExportError: Error, LocalizedError {
    case encodeFailed
    case decodeFailed
    case unsupportedVersion(String)

    var errorDescription: String? {
        switch self {
        case .encodeFailed: return "Failed to encode export file."
        case .decodeFailed: return "Failed to read export file. The file may be corrupted or not a Vibe Pocket export."
        case .unsupportedVersion(let v): return "Unsupported export version: \(v)."
        }
    }
}

/// Outcome of `apply(envelope:into:)`. Reports which items actually landed in
/// the store vs which were ignored because they already existed.
struct ImportResult: Sendable, Equatable {
    var insertedProjects: Int = 0
    var skippedProjects: Int = 0
    var insertedKeys: Int = 0
    var skippedKeys: Int = 0

    var totalSeen: Int { insertedProjects + skippedProjects + insertedKeys + skippedKeys }
}

struct ExportService {

    // MARK: Encoders / decoders

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.dataEncodingStrategy = .base64
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        d.dataDecodingStrategy = .base64
        return d
    }

    // MARK: Export

    /// Serialize the in-memory projects to a `.vp` JSON Data blob.
    ///
    /// `salt` should be the master-password salt (so importers can re-derive
    /// the same vault key from the user's password).
    func encode(projects: [Project], salt: Data) throws -> Data {
        let envelope = ExportEnvelope(
            version: ExportEnvelope.currentVersion,
            app: ExportEnvelope.appIdentifier,
            exportedAt: .now,
            encrypted: true,
            algorithm: ExportEnvelope.algorithm,
            kdf: ExportEnvelope.kdfName,
            kdfIterations: ExportEnvelope.kdfIterations,
            salt: salt,
            projects: projects.map { project in
                ExportProject(
                    id: project.id,
                    name: project.name,
                    sfSymbol: project.sfSymbol,
                    colorHex: project.colorHex,
                    sortOrder: project.sortOrder,
                    createdAt: project.createdAt,
                    updatedAt: project.updatedAt,
                    keys: project.keys
                        .sorted(by: { $0.sortOrder < $1.sortOrder })
                        .map { key in
                            ExportKey(
                                id: key.id,
                                name: key.name,
                                encryptedValue: key.encryptedValue,
                                nonce: key.nonce,
                                tag: key.tag,
                                environment: key.environment.rawValue,
                                provider: key.provider,
                                accountEmail: key.accountEmail,
                                customEnvironmentLabel: key.customEnvironmentLabel,
                                keyDescription: key.keyDescription,
                                expiresAt: key.expiresAt,
                                serviceURL: key.serviceURL,
                                sortOrder: key.sortOrder,
                                createdAt: key.createdAt,
                                updatedAt: key.updatedAt
                            )
                        },
                    profile: project.profile.map { p in
                        ExportProfile(
                            id: p.id, name: p.name, sfSymbol: p.sfSymbol,
                            colorHex: p.colorHex, sortOrder: p.sortOrder,
                            createdAt: p.createdAt, updatedAt: p.updatedAt
                        )
                    }
                )
            }
        )

        do { return try encoder.encode(envelope) }
        catch { throw ExportError.encodeFailed }
    }

    // MARK: Import

    func decode(_ data: Data) throws -> ExportEnvelope {
        let envelope: ExportEnvelope
        do { envelope = try decoder.decode(ExportEnvelope.self, from: data) }
        catch { throw ExportError.decodeFailed }

        guard envelope.version == ExportEnvelope.currentVersion else {
            throw ExportError.unsupportedVersion(envelope.version)
        }
        return envelope
    }

    /// Materialize an imported envelope into the given SwiftData context.
    /// Existing items with matching UUIDs are skipped (idempotent import).
    /// Returns counts so callers can show how many were inserted / skipped.
    @discardableResult
    @MainActor
    func apply(envelope: ExportEnvelope, into context: ModelContext) throws -> ImportResult {
        let existingKeyIDs = Set(
            (try? context.fetch(FetchDescriptor<APIKey>()).map(\.id)) ?? []
        )
        var existingProjectsByID: [UUID: Project] = [:]
        for p in (try? context.fetch(FetchDescriptor<Project>())) ?? [] {
            existingProjectsByID[p.id] = p
        }
        var existingProfilesByID: [UUID: Profile] = [:]
        for p in (try? context.fetch(FetchDescriptor<Profile>())) ?? [] {
            existingProfilesByID[p.id] = p
        }

        var result = ImportResult()

        for ep in envelope.projects {
            // Resolve / create the parent profile first.
            let parentProfile: Profile?
            if let pSnap = ep.profile {
                if let existing = existingProfilesByID[pSnap.id] {
                    parentProfile = existing
                } else {
                    let newProfile = Profile(
                        id: pSnap.id,
                        name: pSnap.name,
                        sfSymbol: pSnap.sfSymbol,
                        colorHex: pSnap.colorHex,
                        sortOrder: pSnap.sortOrder,
                        createdAt: pSnap.createdAt,
                        updatedAt: pSnap.updatedAt
                    )
                    context.insert(newProfile)
                    existingProfilesByID[pSnap.id] = newProfile
                    parentProfile = newProfile
                }
            } else {
                // Legacy `.vp` without profile metadata — fall back to whatever
                // profile exists (or nil; ProfileService.bootstrap will rehome).
                parentProfile = existingProfilesByID.values.sorted(by: { $0.sortOrder < $1.sortOrder }).first
            }

            let project: Project
            if let existing = existingProjectsByID[ep.id] {
                project = existing
                if project.profile == nil { project.profile = parentProfile }
                result.skippedProjects += 1
            } else {
                project = Project(
                    id: ep.id,
                    name: ep.name,
                    sfSymbol: ep.sfSymbol,
                    colorHex: ep.colorHex,
                    sortOrder: ep.sortOrder,
                    createdAt: ep.createdAt,
                    updatedAt: ep.updatedAt,
                    profile: parentProfile
                )
                context.insert(project)
                result.insertedProjects += 1
            }

            for ek in ep.keys {
                if existingKeyIDs.contains(ek.id) {
                    result.skippedKeys += 1
                    continue
                }
                let key = APIKey(
                    id: ek.id,
                    name: ek.name,
                    encryptedValue: ek.encryptedValue,
                    nonce: ek.nonce,
                    tag: ek.tag,
                    environment: KeyEnvironment(rawValue: ek.environment) ?? .custom,
                    provider: ek.provider,
                    accountEmail: ek.accountEmail,
                    customEnvironmentLabel: ek.customEnvironmentLabel,
                    keyDescription: ek.keyDescription,
                    expiresAt: ek.expiresAt,
                    serviceURL: ek.serviceURL,
                    sortOrder: ek.sortOrder,
                    createdAt: ek.createdAt,
                    updatedAt: ek.updatedAt,
                    project: project
                )
                context.insert(key)
                result.insertedKeys += 1
            }
        }
        try context.save()
        return result
    }
}

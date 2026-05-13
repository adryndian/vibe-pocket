//  DuplicateService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Helpers for cloning Projects and APIKeys. Used by both the context menu
//  and the ⌘D keyboard shortcut.

import Foundation
import SwiftData

@MainActor
enum DuplicateService {

    /// Duplicate a key into the same project. Keeps the encrypted blob — no
    /// re-encryption needed since we already have a valid (ciphertext, nonce,
    /// tag) tuple.
    @discardableResult
    static func duplicate(_ key: APIKey, in context: ModelContext) -> APIKey {
        let copy = APIKey(
            name: "\(key.name) Copy",
            encryptedValue: key.encryptedValue,
            nonce: key.nonce,
            tag: key.tag,
            environment: key.environment,
            provider: key.provider,
            accountEmail: key.accountEmail,
            customEnvironmentLabel: key.customEnvironmentLabel,
            keyDescription: key.keyDescription,
            expiresAt: key.expiresAt,
            serviceURL: key.serviceURL,
            sortOrder: nextKeySortOrder(in: key.project),
            project: key.project
        )
        context.insert(copy)
        try? context.save()
        return copy
    }

    /// Duplicate a project including all its keys (which share encrypted blobs).
    @discardableResult
    static func duplicate(_ project: Project, in context: ModelContext) -> Project {
        let copy = Project(
            name: "\(project.name) Copy",
            sfSymbol: project.sfSymbol,
            colorHex: project.colorHex,
            sortOrder: nextProjectSortOrder(in: context)
        )
        context.insert(copy)
        for original in project.keys.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            let cloned = APIKey(
                name: original.name,
                encryptedValue: original.encryptedValue,
                nonce: original.nonce,
                tag: original.tag,
                environment: original.environment,
                provider: original.provider,
                accountEmail: original.accountEmail,
                customEnvironmentLabel: original.customEnvironmentLabel,
                keyDescription: original.keyDescription,
                expiresAt: original.expiresAt,
                serviceURL: original.serviceURL,
                sortOrder: original.sortOrder,
                project: copy
            )
            context.insert(cloned)
        }
        try? context.save()
        return copy
    }

    // MARK: - Sort order helpers

    static func nextKeySortOrder(in project: Project?) -> Int {
        guard let project else { return 0 }
        return (project.keys.map(\.sortOrder).max() ?? -1) + 1
    }

    static func nextProjectSortOrder(in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<Project>(
            sortBy: [SortDescriptor(\.sortOrder, order: .reverse)]
        )
        let max = (try? context.fetch(descriptor).first?.sortOrder) ?? -1
        return max + 1
    }
}

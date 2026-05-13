//  VaultDataService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Helpers that operate on the SwiftData store as a whole — currently just
//  "wipe everything", used when the vault gets reset or when we detect
//  orphaned encrypted blobs from a previous schema.

import Foundation
import SwiftData
import CryptoKit

@MainActor
enum VaultDataService {

    /// Delete every Project and APIKey from the given context. The cascade
    /// delete rule on Project would normally cover keys, but we sweep both
    /// just to be safe.
    static func wipeAll(in context: ModelContext) {
        if let projects = try? context.fetch(FetchDescriptor<Project>()) {
            for project in projects { context.delete(project) }
        }
        if let keys = try? context.fetch(FetchDescriptor<APIKey>()) {
            for key in keys { context.delete(key) }
        }
        try? context.save()
    }

    /// Count of orphaned keys whose ciphertext can't be opened with the given
    /// vault key. Useful for showing "X keys couldn't be decrypted — clean up?"
    /// banners. Pass `nil` vault key to count all keys.
    static func orphanedKeyCount(in context: ModelContext,
                                 vaultKey: VaultKeyChecker) -> Int {
        guard let keys = try? context.fetch(FetchDescriptor<APIKey>()) else { return 0 }
        return keys.filter { !vaultKey.canDecrypt(key: $0) }.count
    }

    /// Remove keys that can't be decrypted with the given vault key.
    @discardableResult
    static func removeOrphanedKeys(in context: ModelContext,
                                   vaultKey: VaultKeyChecker) -> Int {
        guard let keys = try? context.fetch(FetchDescriptor<APIKey>()) else { return 0 }
        var removed = 0
        for key in keys where !vaultKey.canDecrypt(key: key) {
            context.delete(key)
            removed += 1
        }
        if removed > 0 { try? context.save() }
        return removed
    }
}

/// Lightweight protocol so views can pass either an `EncryptionService` +
/// `SymmetricKey` or any test double without coupling.
protocol VaultKeyChecker {
    func canDecrypt(key: APIKey) -> Bool
}

struct LiveVaultKeyChecker: VaultKeyChecker {
    let encryption: EncryptionService
    let vaultKey: SymmetricKey

    func canDecrypt(key: APIKey) -> Bool {
        let sealed = SealedValue(
            ciphertext: key.encryptedValue,
            nonce: key.nonce,
            tag: key.tag
        )
        return (try? encryption.decryptData(sealed, using: vaultKey)) != nil
    }
}

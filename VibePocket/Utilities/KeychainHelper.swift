//  KeychainHelper.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Thin wrapper around the Security framework for storing small pieces of
//  sensitive data (master password hash, salt, PIN hash). Per rules.md §E.5
//  we always use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` so secrets
//  are tied to the device and never sync to iCloud.

import Foundation
import Security
import LocalAuthentication

enum KeychainError: Error, LocalizedError {
    case unhandled(OSStatus)
    case unexpectedData
    case accessControlFailed(Error)

    var errorDescription: String? {
        switch self {
        case .unhandled(let status):
            return "Keychain error: \(status) (\(SecCopyErrorMessageString(status, nil) as String? ?? "unknown"))"
        case .unexpectedData:
            return "Keychain returned unexpected data."
        case .accessControlFailed(let err):
            return "Could not create Keychain access control: \(err.localizedDescription)"
        }
    }
}

enum KeychainHelper {

    /// Service identifier used to namespace all VP keychain items.
    static let service = "com.vibepocket.app.vault"

    // MARK: - CRUD

    static func save(_ data: Data, account: String) throws {
        // Delete existing item first to avoid `errSecDuplicateItem`.
        try? delete(account: account)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.unhandled(status) }
    }

    /// Save a piece of data that's only accessible after biometric auth.
    ///
    /// Uses `SecAccessControl` with `.biometryCurrentSet` so that the item is
    /// invalidated whenever the user enrolls a new face / fingerprint — that
    /// way an attacker who steals the device and adds their own biometric
    /// can't decrypt the vault.
    static func saveBiometric(_ data: Data, account: String) throws {
        try? delete(account: account)

        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryCurrentSet,
            &error
        ) else {
            if let e = error?.takeRetainedValue() {
                throw KeychainError.accessControlFailed(e as Error)
            }
            throw KeychainError.unhandled(errSecParam)
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessControl as String: access,
            kSecValueData as String: data,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.unhandled(status) }
    }

    /// Read a biometric-protected item. The system will prompt for Face ID /
    /// Touch ID automatically. Returns `nil` if user cancels.
    static func readBiometric(account: String, prompt: String) throws -> Data? {
        let ctx = LAContext()
        ctx.localizedReason = prompt
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: ctx,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw KeychainError.unexpectedData }
            return data
        case errSecItemNotFound:
            return nil
        case errSecUserCanceled, errSecAuthFailed:
            return nil
        default:
            throw KeychainError.unhandled(status)
        }
    }

    static func read(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw KeychainError.unexpectedData }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unhandled(status)
        }
    }

    static func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandled(status)
        }
    }

    // MARK: - Convenience

    static func saveString(_ string: String, account: String) throws {
        guard let data = string.data(using: .utf8) else { throw KeychainError.unexpectedData }
        try save(data, account: account)
    }

    static func readString(account: String) throws -> String? {
        guard let data = try read(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func reset() throws {
        for account in Account.all {
            try delete(account: account)
        }
    }
}

// MARK: - Account constants

extension KeychainHelper {
    enum Account {
        static let masterPasswordHash  = "vp.masterPassword.hash"
        static let masterPasswordSalt  = "vp.masterPassword.salt"
        static let pinSalt             = "vp.pin.salt"
        /// `(nonce ‖ tag ‖ ciphertext)` of the raw 32-byte vault key,
        /// encrypted with PBKDF2(PIN, pinSalt).
        static let pinSealedVaultKey   = "vp.pin.sealedVaultKey"
        /// Raw 32-byte vault key, protected by `.biometryCurrentSet` ACL.
        /// Only present when the user has biometric unlock enabled.
        static let biometricVaultKey   = "vp.biometric.vaultKey"
        static let biometricEnabled    = "vp.biometric.enabled"
        static let lockoutUntil        = "vp.lockout.until"

        static let all: [String] = [
            masterPasswordHash,
            masterPasswordSalt,
            pinSalt,
            pinSealedVaultKey,
            biometricVaultKey,
            biometricEnabled,
            lockoutUntil,
        ]
    }
}

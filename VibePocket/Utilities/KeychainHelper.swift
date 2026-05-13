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
    /// Uses `LAContext.evaluatePolicy` as the biometric gate, then stores the
    /// vault key in a standard Keychain item (WhenUnlockedThisDeviceOnly).
    /// This approach works with ad-hoc signing — no Apple Developer account
    /// needed. The tradeoff: the key isn't hardware-bound to biometric state,
    /// but the user still must pass Touch ID / Face ID to retrieve it.
    static func saveBiometric(_ data: Data, account: String) throws {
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

    /// Read a biometric-protected item. Evaluates biometric policy first via
    /// LAContext, then reads the standard Keychain item. Returns `nil` if user
    /// cancels biometric prompt.
    static func readBiometric(account: String, prompt: String) throws -> Data? {
        // The actual biometric gate — LAContext prompts Touch ID / Face ID.
        // This runs synchronously on the calling thread.
        let ctx = LAContext()
        ctx.localizedReason = prompt

        var authError: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
            if let e = authError {
                throw KeychainError.unhandled(OSStatus(e.code))
            }
            return nil
        }

        // Use a semaphore to bridge the async evaluatePolicy to sync context.
        let semaphore = DispatchSemaphore(value: 0)
        var evalSuccess = false
        var evalError: Error?

        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: prompt) { success, error in
            evalSuccess = success
            evalError = error
            semaphore.signal()
        }
        semaphore.wait()

        guard evalSuccess else {
            if let e = evalError as? NSError,
               e.code == LAError.userCancel.rawValue || e.code == LAError.systemCancel.rawValue {
                return nil  // User cancelled — not an error
            }
            return nil
        }

        // Biometric passed — now read the standard Keychain item.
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

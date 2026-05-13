//  AuthService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Orchestrates the layered auth flow described in PRD §7:
//
//      Biometric (FaceID/TouchID) → PIN (6 digits) → Master Password
//
//  Storage model:
//      • Master password is NEVER stored — only its SHA-256(pw ‖ salt) verifier.
//      • The 32-byte AES vault key is stored TWICE (when those methods are enabled):
//          – `pinSealedVaultKey`  : AES-GCM(vaultKey, key = PBKDF2(PIN, pinSalt))
//          – `biometricVaultKey`  : raw vaultKey under a `.biometryCurrentSet`
//                                   Keychain ACL (OS prompts Face/Touch ID).
//      • If biometric set changes (new face/finger enrolled), the biometric
//        item is automatically invalidated by the OS → user falls back to PIN
//        or master password.

import Foundation
import CryptoKit
import LocalAuthentication
import Observation
import os

// MARK: - Errors

enum AuthError: Error, LocalizedError {
    case notSetup
    case wrongPassword
    case wrongPIN
    case lockedOut(until: Date)
    case biometricUnavailable
    case biometricFailed
    case biometricNotEnabled
    case biometricNoStoredKey
    case passwordTooShort
    case pinFormatInvalid
    case keychainFailure(Error)

    var errorDescription: String? {
        switch self {
        case .notSetup:              return "Vault has not been set up yet."
        case .wrongPassword:         return "Incorrect master password."
        case .wrongPIN:              return "Incorrect PIN."
        case .lockedOut(let until):
            return "Too many failed attempts. Try again after \(until.formatted(date: .omitted, time: .shortened))."
        case .biometricUnavailable:  return "Biometric authentication is not available on this device."
        case .biometricFailed:       return "Biometric authentication failed or was cancelled."
        case .biometricNotEnabled:   return "Biometric unlock is not enabled. Enable it in Settings."
        case .biometricNoStoredKey:  return "Biometric vault key not found. Please unlock with PIN or master password."
        case .passwordTooShort:      return "Master password must be at least 8 characters."
        case .pinFormatInvalid:      return "PIN must be exactly 6 digits."
        case .keychainFailure(let e): return "Keychain error: \(e.localizedDescription)"
        }
    }
}

// MARK: - Auth state

enum AuthState: Equatable, Sendable {
    case needsOnboarding
    case locked
    case unlocked
}

/// Methods the user can use to unlock the vault on launch.
enum UnlockMethod: Hashable {
    case biometric
    case pin
    case masterPassword
}

// MARK: - Service

@MainActor
@Observable
final class AuthService {

    private(set) var state: AuthState = .locked
    private(set) var vaultKey: SymmetricKey?
    private(set) var failedAttempts: Int = 0
    private(set) var lockoutUntil: Date?

    /// True if `refreshState()` detected and auto-cleared a legacy vault
    /// (master password set up under an older schema). When this happens,
    /// any encrypted data persisted by the old vault is orphaned and must
    /// be wiped — `ContentView` reads this flag and clears SwiftData.
    private(set) var didAutoResetLegacyVault: Bool = false

    private let encryption: EncryptionService
    private let logger = Logger(subsystem: "com.vibepocket.app", category: "auth")

    init(encryption: EncryptionService = EncryptionService()) {
        self.encryption = encryption
        refreshState()
    }

    // MARK: - Setup state

    /// The vault is considered "fully set up" only if all three required
    /// pieces are present in Keychain: master password verifier, PIN salt,
    /// and a PIN-sealed copy of the vault key. (Biometric is optional.)
    ///
    /// Vaults set up under an older auth schema may have the master password
    /// pieces but not `pinSealedVaultKey` — they're treated as needing
    /// re-onboarding.
    var isSetup: Bool {
        let mp = (try? KeychainHelper.read(account: KeychainHelper.Account.masterPasswordHash)) ?? nil
        let pinSeal = (try? KeychainHelper.read(account: KeychainHelper.Account.pinSealedVaultKey)) ?? nil
        return mp != nil && pinSeal != nil
    }

    func refreshState() {
        // If we find a partial / legacy setup (e.g. master password set but no
        // PIN-sealed vault key), wipe and start fresh so the user gets the
        // current onboarding flow.
        let mp = (try? KeychainHelper.read(account: KeychainHelper.Account.masterPasswordHash)) ?? nil
        let pinSeal = (try? KeychainHelper.read(account: KeychainHelper.Account.pinSealedVaultKey)) ?? nil
        if mp != nil && pinSeal == nil {
            logger.warning("Detected partial / legacy vault setup. Resetting.")
            try? KeychainHelper.reset()
            didAutoResetLegacyVault = true
        }
        state = isSetup ? .locked : .needsOnboarding
        // Restore lockout from Keychain if present.
        if let data = (try? KeychainHelper.read(account: KeychainHelper.Account.lockoutUntil)) ?? nil,
           let str = String(data: data, encoding: .utf8),
           let ts = TimeInterval(str) {
            let until = Date(timeIntervalSince1970: ts)
            if until > .now { lockoutUntil = until }
        }
    }

    // MARK: - Onboarding

    /// Result of `setupVault` — communicates partial success when biometric
    /// can't be enabled (e.g. the bundle isn't signed) but the rest of the
    /// vault is fine.
    struct SetupResult {
        let biometricEnabled: Bool
        let biometricSkippedReason: String?
    }

    /// First-launch setup. Derives the AES vault key from the master password,
    /// then stores it (1) encrypted under the PIN, and (2) optionally under
    /// biometric ACL — so future unlocks don't need the master password.
    @discardableResult
    func setupVault(masterPassword: String, pin: String, enableBiometric: Bool) throws -> SetupResult {
        guard masterPassword.count >= 8 else { throw AuthError.passwordTooShort }
        guard pin.count == 6, pin.allSatisfy(\.isNumber) else { throw AuthError.pinFormatInvalid }

        let mpSalt = encryption.randomSalt()
        let pinSalt = encryption.randomSalt()

        // Master password verifier (so we can confirm the password before
        // running the expensive PBKDF2 a second time).
        let mpHash = try encryption.verifierHash(password: masterPassword, salt: mpSalt)

        // Derive the actual AES vault key from the master password.
        let vaultKey = try encryption.deriveKey(from: masterPassword, salt: mpSalt)
        let rawVaultKey = vaultKey.withUnsafeBytes { Data($0) }

        // Derive a separate key from the PIN, and seal the vault key with it.
        let pinKey = try encryption.deriveKey(from: pin, salt: pinSalt)
        let pinSealed = try encryption.encryptData(rawVaultKey, using: pinKey)

        // Mandatory pieces — these must succeed.
        do {
            try KeychainHelper.save(mpHash, account: KeychainHelper.Account.masterPasswordHash)
            try KeychainHelper.save(mpSalt, account: KeychainHelper.Account.masterPasswordSalt)
            try KeychainHelper.save(pinSalt, account: KeychainHelper.Account.pinSalt)
            try KeychainHelper.save(pinSealed.toBlob(),
                                    account: KeychainHelper.Account.pinSealedVaultKey)
        } catch {
            throw AuthError.keychainFailure(error)
        }

        // Biometric is best-effort — failure here shouldn't undo the whole
        // setup. The user can re-enable it from Settings once the app is
        // signed properly.
        var biometricStored = false
        var biometricSkipped: String?
        if enableBiometric {
            do {
                try KeychainHelper.saveBiometric(rawVaultKey,
                                                 account: KeychainHelper.Account.biometricVaultKey)
                biometricStored = true
            } catch let err as KeychainError {
                biometricSkipped = self.explainBiometric(err)
                logger.warning("Biometric setup skipped: \(err.localizedDescription, privacy: .public)")
            } catch {
                biometricSkipped = error.localizedDescription
            }
        }
        try? KeychainHelper.saveString(
            biometricStored ? "1" : "0",
            account: KeychainHelper.Account.biometricEnabled
        )

        self.vaultKey = vaultKey
        self.state = .unlocked
        self.failedAttempts = 0
        logger.info("Vault setup complete. Biometric=\(biometricStored, privacy: .public)")

        return SetupResult(biometricEnabled: biometricStored,
                           biometricSkippedReason: biometricSkipped)
    }

    private func explainBiometric(_ err: KeychainError) -> String {
        if case .unhandled(let status) = err, status == -34018 {
            return "Biometric unlock could not be enabled because the app isn't code-signed. You can still use PIN and master password. After signing the app, re-enable biometric in Settings."
        }
        return err.localizedDescription
    }

    // MARK: - Unlock: master password

    func unlock(withMasterPassword password: String) throws {
        try assertNotLockedOut()
        guard let mpHash = try keychainRead(KeychainHelper.Account.masterPasswordHash),
              let mpSalt = try keychainRead(KeychainHelper.Account.masterPasswordSalt)
        else { throw AuthError.notSetup }

        let candidateHash = try encryption.verifierHash(password: password, salt: mpSalt)
        guard constantTimeEqual(candidateHash, mpHash) else {
            registerFailedAttempt(maxAttempts: 3)
            throw AuthError.wrongPassword
        }

        let key = try encryption.deriveKey(from: password, salt: mpSalt)
        self.vaultKey = key
        self.state = .unlocked
        clearFailedAttempts()
        logger.info("Unlocked via master password.")
    }

    // MARK: - Unlock: PIN

    func unlock(withPIN pin: String) throws {
        try assertNotLockedOut()
        guard pin.count == 6, pin.allSatisfy(\.isNumber) else {
            throw AuthError.pinFormatInvalid
        }

        guard let pinSalt = try keychainRead(KeychainHelper.Account.pinSalt),
              let blob = try keychainRead(KeychainHelper.Account.pinSealedVaultKey),
              let sealed = SealedValue(blob: blob)
        else { throw AuthError.notSetup }

        let pinKey = try encryption.deriveKey(from: pin, salt: pinSalt)
        let rawVaultKey: Data
        do {
            rawVaultKey = try encryption.decryptData(sealed, using: pinKey)
        } catch {
            registerFailedAttempt(maxAttempts: 5)
            throw AuthError.wrongPIN
        }

        self.vaultKey = SymmetricKey(data: rawVaultKey)
        self.state = .unlocked
        clearFailedAttempts()
        logger.info("Unlocked via PIN.")
    }

    // MARK: - Unlock: biometric

    func canUseBiometric() -> Bool {
        guard biometricEnabled, biometryType != .none else { return false }
        // The vault key item exists in keychain (we don't actually read it
        // here — that would prompt biometric). We use an LAContext set to
        // `interactionNotAllowed` so SecItemCopyMatching fails with
        // `errSecInteractionNotAllowed` if the item is present but locked.
        let ctx = LAContext()
        ctx.interactionNotAllowed = true
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainHelper.service,
            kSecAttrAccount as String: KeychainHelper.Account.biometricVaultKey,
            kSecUseAuthenticationContext as String: ctx,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        let status = SecItemCopyMatching(q as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    func unlockWithBiometric() async throws {
        try assertNotLockedOut()
        guard biometricEnabled else { throw AuthError.biometricNotEnabled }
        guard biometryType != .none else { throw AuthError.biometricUnavailable }

        // SecItemCopyMatching on a biometric-protected item triggers the OS
        // biometric prompt synchronously. Do it on a background task so the UI
        // stays responsive while the system sheet animates in.
        let account = KeychainHelper.Account.biometricVaultKey
        let prompt = "Unlock your Vibe Pocket vault"

        let raw: Data? = try await Task.detached(priority: .userInitiated) {
            try KeychainHelper.readBiometric(account: account, prompt: prompt)
        }.value

        guard let raw else {
            throw AuthError.biometricFailed
        }
        guard raw.count == EncryptionService.keyLength else {
            throw AuthError.biometricNoStoredKey
        }

        self.vaultKey = SymmetricKey(data: raw)
        self.state = .unlocked
        clearFailedAttempts()
        logger.info("Unlocked via biometric.")
    }

    // MARK: - Lock

    func lock() {
        vaultKey = nil
        state = isSetup ? .locked : .needsOnboarding
        logger.info("Vault locked.")
    }

    // MARK: - Biometric toggle (post-setup)

    var biometricEnabled: Bool {
        (try? KeychainHelper.readString(account: KeychainHelper.Account.biometricEnabled)) == "1"
    }

    /// Enable biometric unlock. Requires the vault to be currently unlocked so
    /// we have the in-memory vault key to store.
    func enableBiometric() throws {
        guard let key = vaultKey else {
            throw AuthError.biometricNotEnabled
        }
        let raw = key.withUnsafeBytes { Data($0) }
        do {
            try KeychainHelper.saveBiometric(raw, account: KeychainHelper.Account.biometricVaultKey)
            try KeychainHelper.saveString("1", account: KeychainHelper.Account.biometricEnabled)
            logger.info("Biometric unlock enabled.")
        } catch let err as KeychainError {
            // Surface a friendly message for the common -34018 / unsigned bundle case.
            throw AuthError.keychainFailure(NSError(
                domain: "VibePocket.Biometric",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: explainBiometric(err)]
            ))
        } catch {
            throw AuthError.keychainFailure(error)
        }
    }

    func disableBiometric() throws {
        do {
            try KeychainHelper.delete(account: KeychainHelper.Account.biometricVaultKey)
            try KeychainHelper.saveString("0", account: KeychainHelper.Account.biometricEnabled)
        } catch {
            throw AuthError.keychainFailure(error)
        }
        logger.info("Biometric unlock disabled.")
    }

    var biometryType: LABiometryType {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return ctx.biometryType
    }

    /// Methods the user can pick from on the lock screen, ordered by preference.
    var availableUnlockMethods: [UnlockMethod] {
        var methods: [UnlockMethod] = []
        if canUseBiometric() {
            methods.append(.biometric)
        }
        // PIN and master password are always available once the vault is set up.
        methods.append(.pin)
        methods.append(.masterPassword)
        return methods
    }

    // MARK: - Reset

    /// Wipe the entire vault — Keychain credentials AND (caller's
    /// responsibility) the SwiftData store. Callers that have access to the
    /// `ModelContext` should pass it in so the encrypted blobs get cleared
    /// together with the keys that would decrypt them.
    func resetVault() throws {
        try KeychainHelper.reset()
        vaultKey = nil
        failedAttempts = 0
        lockoutUntil = nil
        didAutoResetLegacyVault = false
        state = .needsOnboarding
    }

    /// Mark the legacy-reset flag as consumed (ContentView calls this once
    /// it has wiped the SwiftData store).
    func acknowledgeLegacyResetHandled() {
        didAutoResetLegacyVault = false
    }

    // MARK: - Internal helpers

    private func keychainRead(_ account: String) throws -> Data? {
        do { return try KeychainHelper.read(account: account) }
        catch { throw AuthError.keychainFailure(error) }
    }

    private func assertNotLockedOut() throws {
        if let until = lockoutUntil, until > .now {
            throw AuthError.lockedOut(until: until)
        }
        if lockoutUntil != nil { lockoutUntil = nil }
    }

    private func registerFailedAttempt(maxAttempts: Int) {
        failedAttempts += 1
        if failedAttempts >= maxAttempts {
            let until = Date.now.addingTimeInterval(30 * 60)
            lockoutUntil = until
            try? KeychainHelper.saveString(
                "\(until.timeIntervalSince1970)",
                account: KeychainHelper.Account.lockoutUntil
            )
            failedAttempts = 0
        }
    }

    private func clearFailedAttempts() {
        failedAttempts = 0
        lockoutUntil = nil
        try? KeychainHelper.delete(account: KeychainHelper.Account.lockoutUntil)
    }

    private func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }
}

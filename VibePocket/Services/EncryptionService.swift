//  EncryptionService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  AES-256-GCM symmetric encryption + PBKDF2-SHA256 key derivation.
//  See PRD §6.2 and rules.md §F for the exact contract.

import Foundation
import CryptoKit
import CommonCrypto

// MARK: - Sealed value

/// Output of an `encrypt` call. We split nonce + tag from ciphertext so the
/// SwiftData model can mirror the wire format used in `.vp` exports.
struct SealedValue: Sendable, Equatable {
    let ciphertext: Data
    let nonce: Data         // 12 bytes (96-bit GCM nonce)
    let tag: Data           // 16 bytes (128-bit GCM tag)
}

// MARK: - Errors

enum EncryptionError: Error, LocalizedError {
    case keyDerivationFailed
    case invalidNonce
    case decryptionFailed
    case invalidUTF8

    var errorDescription: String? {
        switch self {
        case .keyDerivationFailed: return "Failed to derive encryption key from password."
        case .invalidNonce:        return "Invalid AES-GCM nonce length (expected 12 bytes)."
        case .decryptionFailed:    return "Decryption failed — wrong password or data was tampered with."
        case .invalidUTF8:         return "Decrypted data is not valid UTF-8."
        }
    }
}

// MARK: - Service

protocol EncryptionServicing: Sendable {
    func deriveKey(from password: String, salt: Data) throws -> SymmetricKey
    func encrypt(_ plaintext: String, using key: SymmetricKey) throws -> SealedValue
    func decrypt(_ sealed: SealedValue, using key: SymmetricKey) throws -> String
    func randomBytes(_ count: Int) -> Data
}

struct EncryptionService: EncryptionServicing {

    /// PBKDF2 iterations — fixed at 100k per PRD §6.2 / rules.md §E.4.
    static let kdfIterations: UInt32 = 100_000
    static let saltLength = 16
    static let keyLength = 32     // 256-bit
    static let nonceLength = 12   // 96-bit GCM
    static let tagLength = 16     // 128-bit GCM

    // MARK: Key derivation

    func deriveKey(from password: String, salt: Data) throws -> SymmetricKey {
        guard let passwordData = password.data(using: .utf8) else {
            throw EncryptionError.invalidUTF8
        }

        var derived = Data(count: Self.keyLength)
        let status = derived.withUnsafeMutableBytes { derivedBytes -> Int32 in
            salt.withUnsafeBytes { saltBytes -> Int32 in
                passwordData.withUnsafeBytes { pwBytes -> Int32 in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwBytes.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        Self.kdfIterations,
                        derivedBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        Self.keyLength
                    )
                }
            }
        }

        guard status == kCCSuccess else { throw EncryptionError.keyDerivationFailed }
        return SymmetricKey(data: derived)
    }

    // MARK: Encrypt / decrypt

    func encrypt(_ plaintext: String, using key: SymmetricKey) throws -> SealedValue {
        guard let plaintextData = plaintext.data(using: .utf8) else {
            throw EncryptionError.invalidUTF8
        }
        return try encryptData(plaintextData, using: key)
    }

    func decrypt(_ sealed: SealedValue, using key: SymmetricKey) throws -> String {
        let data = try decryptData(sealed, using: key)
        guard let plaintext = String(data: data, encoding: .utf8) else {
            throw EncryptionError.invalidUTF8
        }
        return plaintext
    }

    func encryptData(_ plaintext: Data, using key: SymmetricKey) throws -> SealedValue {
        // CryptoKit auto-generates a fresh random nonce. Per rules.md §E.3 we
        // never reuse nonces.
        let sealed = try AES.GCM.seal(plaintext, using: key)
        return SealedValue(
            ciphertext: sealed.ciphertext,
            nonce: Data(sealed.nonce),
            tag: sealed.tag
        )
    }

    func decryptData(_ sealed: SealedValue, using key: SymmetricKey) throws -> Data {
        guard sealed.nonce.count == Self.nonceLength else { throw EncryptionError.invalidNonce }

        do {
            let nonce = try AES.GCM.Nonce(data: sealed.nonce)
            let box = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: sealed.ciphertext,
                tag: sealed.tag
            )
            return try AES.GCM.open(box, using: key)
        } catch is CryptoKitError {
            throw EncryptionError.decryptionFailed
        } catch let error as EncryptionError {
            throw error
        } catch {
            throw EncryptionError.decryptionFailed
        }
    }

    // MARK: Random helpers

    func randomBytes(_ count: Int) -> Data {
        var bytes = Data(count: count)
        let result = bytes.withUnsafeMutableBytes { ptr -> Int32 in
            guard let base = ptr.baseAddress else { return -1 }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        // SecRandom should never fail on Apple platforms, but fall back to
        // CryptoKit's RNG if it does.
        if result != errSecSuccess {
            bytes = Data(SymmetricKey(size: .init(bitCount: count * 8)).withUnsafeBytes { Data($0) })
        }
        return bytes
    }

    func randomSalt() -> Data { randomBytes(Self.saltLength) }
}

// MARK: - Hashing helpers (for verifying master password / PIN)

extension EncryptionService {
    /// Returns SHA-256 of `password || salt` — used as a verifier stored in
    /// Keychain. The actual encryption key is derived separately with PBKDF2.
    func verifierHash(password: String, salt: Data) throws -> Data {
        guard let pwData = password.data(using: .utf8) else { throw EncryptionError.invalidUTF8 }
        var hasher = SHA256()
        hasher.update(data: pwData)
        hasher.update(data: salt)
        return Data(hasher.finalize())
    }
}

// MARK: - SealedValue codec for compact Keychain storage
//
// Format on disk: [12-byte nonce][16-byte tag][N-byte ciphertext]

extension SealedValue {
    /// Pack `(nonce ‖ tag ‖ ciphertext)` into a single `Data` blob for storage.
    func toBlob() -> Data {
        var blob = Data(capacity: nonce.count + tag.count + ciphertext.count)
        blob.append(nonce)
        blob.append(tag)
        blob.append(ciphertext)
        return blob
    }

    /// Parse a packed blob produced by `toBlob()` back into a `SealedValue`.
    init?(blob: Data) {
        let nonceLen = EncryptionService.nonceLength
        let tagLen = EncryptionService.tagLength
        guard blob.count >= nonceLen + tagLen else { return nil }

        let nonce = blob.subdata(in: 0..<nonceLen)
        let tag = blob.subdata(in: nonceLen..<(nonceLen + tagLen))
        let cipher = blob.subdata(in: (nonceLen + tagLen)..<blob.count)
        self.init(ciphertext: cipher, nonce: nonce, tag: tag)
    }
}

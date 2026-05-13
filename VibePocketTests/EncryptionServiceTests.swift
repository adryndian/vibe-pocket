//  EncryptionServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.

import Testing
import Foundation
import CryptoKit
@testable import VibePocket

@Suite("EncryptionService")
struct EncryptionServiceTests {

    let service = EncryptionService()

    @Test("Round-trip: encrypt → decrypt returns original plaintext")
    func roundTrip() throws {
        let salt = service.randomSalt()
        let key = try service.deriveKey(from: "correct-horse-battery", salt: salt)

        let original = "sk_live_abcDEF123_!@#$"
        let sealed = try service.encrypt(original, using: key)
        let decrypted = try service.decrypt(sealed, using: key)

        #expect(decrypted == original)
        #expect(sealed.nonce.count == 12)
        #expect(sealed.tag.count == 16)
    }

    @Test("Decrypt with wrong password fails with .decryptionFailed")
    func wrongPasswordFails() throws {
        let salt = service.randomSalt()
        let correctKey = try service.deriveKey(from: "right-password-1", salt: salt)
        let wrongKey = try service.deriveKey(from: "wrong-password-2", salt: salt)

        let sealed = try service.encrypt("secret", using: correctKey)

        #expect(throws: EncryptionError.self) {
            _ = try service.decrypt(sealed, using: wrongKey)
        }
    }

    @Test("Tampering with ciphertext is detected")
    func tamperingDetected() throws {
        let key = try service.deriveKey(from: "pw", salt: service.randomSalt())
        let sealed = try service.encrypt("payload-that-is-longer-than-zero", using: key)

        // Build a fresh Data buffer with the same bytes, then flip one bit. We
        // rebuild via Array<UInt8> to avoid any slice indexing surprises with
        // Data's startIndex semantics.
        var bytes = Array(sealed.ciphertext)
        #expect(!bytes.isEmpty)
        bytes[0] ^= 0xFF
        let tampered = SealedValue(
            ciphertext: Data(bytes),
            nonce: sealed.nonce,
            tag: sealed.tag
        )

        #expect(throws: EncryptionError.self) {
            _ = try service.decrypt(tampered, using: key)
        }
    }

    @Test("Tampering with auth tag is detected")
    func tagTamperingDetected() throws {
        let key = try service.deriveKey(from: "pw", salt: service.randomSalt())
        let sealed = try service.encrypt("payload", using: key)

        var tagBytes = Array(sealed.tag)
        tagBytes[0] ^= 0xFF
        let tampered = SealedValue(
            ciphertext: sealed.ciphertext,
            nonce: sealed.nonce,
            tag: Data(tagBytes)
        )

        #expect(throws: EncryptionError.self) {
            _ = try service.decrypt(tampered, using: key)
        }
    }

    @Test("Nonces are unique across many encrypts")
    func nonceUniqueness() throws {
        let key = try service.deriveKey(from: "pw", salt: service.randomSalt())
        var seen = Set<Data>()
        for _ in 0..<1000 {
            let sealed = try service.encrypt("x", using: key)
            #expect(!seen.contains(sealed.nonce))
            seen.insert(sealed.nonce)
        }
        #expect(seen.count == 1000)
    }

    @Test("PBKDF2 is deterministic for same password + salt")
    func deterministicKDF() throws {
        let salt = service.randomSalt()
        let a = try service.deriveKey(from: "password", salt: salt)
        let b = try service.deriveKey(from: "password", salt: salt)

        let aData = a.withUnsafeBytes { Data($0) }
        let bData = b.withUnsafeBytes { Data($0) }
        #expect(aData == bData)
        #expect(aData.count == 32)
    }

    @Test("PBKDF2 yields different keys for different salts")
    func saltMattersForKDF() throws {
        let saltA = service.randomSalt()
        let saltB = service.randomSalt()
        let a = try service.deriveKey(from: "password", salt: saltA)
        let b = try service.deriveKey(from: "password", salt: saltB)

        let aData = a.withUnsafeBytes { Data($0) }
        let bData = b.withUnsafeBytes { Data($0) }
        #expect(aData != bData)
    }

    @Test("Verifier hash is stable and changes with salt")
    func verifierHash() throws {
        let salt = service.randomSalt()
        let a = try service.verifierHash(password: "hello", salt: salt)
        let b = try service.verifierHash(password: "hello", salt: salt)
        #expect(a == b)
        #expect(a.count == 32) // SHA-256

        let other = try service.verifierHash(password: "hello", salt: service.randomSalt())
        #expect(a != other)
    }
}

//  KeychainHelperTests.swift
//  Vibe Pocket — Licensed under the MIT License.

import Testing
import Foundation
@testable import VibePocket

@Suite("KeychainHelper", .serialized)
struct KeychainHelperTests {

    /// Use a per-test account name to avoid colliding with the real app state.
    private static let testAccount = "vp.test.\(UUID().uuidString)"

    @Test("Save then read returns same data")
    func roundTrip() throws {
        let account = "vp.roundtrip.\(UUID().uuidString)"
        defer { try? KeychainHelper.delete(account: account) }

        let payload = Data([0xCA, 0xFE, 0xBA, 0xBE, 0x01, 0x02])
        try KeychainHelper.save(payload, account: account)
        let read = try KeychainHelper.read(account: account)
        #expect(read == payload)
    }

    @Test("Read on missing account returns nil (not throw)")
    func readMissing() throws {
        let result = try KeychainHelper.read(account: "vp.does.not.exist.\(UUID().uuidString)")
        #expect(result == nil)
    }

    @Test("Save overwrites existing value (no duplicate error)")
    func overwrites() throws {
        let account = "vp.overwrite.\(UUID().uuidString)"
        defer { try? KeychainHelper.delete(account: account) }

        try KeychainHelper.save(Data([0x01]), account: account)
        try KeychainHelper.save(Data([0x02, 0x03]), account: account)
        let read = try KeychainHelper.read(account: account)
        #expect(read == Data([0x02, 0x03]))
    }

    @Test("Delete then read returns nil")
    func deleteThenRead() throws {
        let account = "vp.delete.\(UUID().uuidString)"
        try KeychainHelper.save(Data([0xFF]), account: account)
        try KeychainHelper.delete(account: account)
        let read = try KeychainHelper.read(account: account)
        #expect(read == nil)
    }

    @Test("String convenience helpers")
    func stringHelpers() throws {
        let account = "vp.string.\(UUID().uuidString)"
        defer { try? KeychainHelper.delete(account: account) }

        try KeychainHelper.saveString("hello-world 🦄", account: account)
        let read = try KeychainHelper.readString(account: account)
        #expect(read == "hello-world 🦄")
    }
}

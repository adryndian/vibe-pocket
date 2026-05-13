//  ProfileServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Exercises the in-memory pieces of ProfileService without spinning up a
//  real SwiftData container. The migration / activation paths that need
//  ModelContext are exercised end-to-end by manual smoke tests in the app.

import Testing
import Foundation
@testable import VibePocket

@Suite("ProfileService — basics", .serialized)
@MainActor
struct ProfileServiceTests {

    private static let activeKey = "profile.activeID"

    @Test("activate persists the chosen ID and exposes it via activeProfileID")
    func activatePersists() {
        // Snapshot + restore UserDefaults so we don't pollute the user's state.
        let saved = UserDefaults.standard.string(forKey: Self.activeKey)
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: Self.activeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.activeKey)
            }
        }

        let svc = ProfileService()
        let id = UUID()
        svc.activate(id)
        #expect(svc.activeProfileID == id)
        #expect(UserDefaults.standard.string(forKey: Self.activeKey) == id.uuidString)
    }

    @Test("Newly initialized service reads back the previously persisted ID")
    func readsPersistedID() {
        let saved = UserDefaults.standard.string(forKey: Self.activeKey)
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: Self.activeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.activeKey)
            }
        }

        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: Self.activeKey)

        let svc = ProfileService()
        #expect(svc.activeProfileID == id)
    }
}

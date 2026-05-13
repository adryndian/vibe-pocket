//  SyncServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  We can't fully exercise SyncService in CI (it needs a security-scoped
//  bookmark for a real folder + a SwiftData context), but we can test:
//
//   1. The default-state observable status is sensible.
//   2. UserDefaults-backed enable/disable round-trips.
//   3. Filename customization persists.

import Testing
import Foundation
@testable import VibePocket

@Suite("SyncService — defaults & toggles", .serialized)
@MainActor
struct SyncServiceTests {

    private static let enabledKey = "sync.enabled"
    private static let bookmarkKey = "sync.folder.bookmark"
    private static let filenameKey = "sync.filename"

    /// Snapshot keys we touch, restore in defer.
    private func sandbox(_ body: () throws -> Void) rethrows {
        let saved = (
            UserDefaults.standard.object(forKey: Self.enabledKey),
            UserDefaults.standard.data(forKey: Self.bookmarkKey),
            UserDefaults.standard.string(forKey: Self.filenameKey)
        )
        defer {
            UserDefaults.standard.set(saved.0, forKey: Self.enabledKey)
            if let b = saved.1 {
                UserDefaults.standard.set(b, forKey: Self.bookmarkKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
            }
            if let f = saved.2 {
                UserDefaults.standard.set(f, forKey: Self.filenameKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.filenameKey)
            }
        }
        try body()
    }

    @Test("Fresh service has no folder set, sync disabled, no errors")
    func freshState() {
        sandbox {
            UserDefaults.standard.removeObject(forKey: Self.enabledKey)
            UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)

            let svc = SyncService()
            #expect(svc.isEnabled == false)
            #expect(svc.status.folderDisplayPath == nil)
            #expect(svc.status.lastError == nil)
            #expect(svc.status.hasIncomingChanges == false)
        }
    }

    @Test("clearFolder wipes both bookmark and enabled flag")
    func clearFolderWipes() {
        sandbox {
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            UserDefaults.standard.set(Data([0xCA, 0xFE]), forKey: Self.bookmarkKey)

            let svc = SyncService()
            svc.clearFolder()
            #expect(UserDefaults.standard.bool(forKey: Self.enabledKey) == false)
            #expect(UserDefaults.standard.data(forKey: Self.bookmarkKey) == nil)
            #expect(svc.status.folderDisplayPath == nil)
        }
    }

    @Test("Default filename is the documented constant")
    func defaultFilename() {
        sandbox {
            UserDefaults.standard.removeObject(forKey: Self.filenameKey)
            let svc = SyncService()
            #expect(svc.customFilename == SyncService.defaultFilename)
            #expect(svc.customFilename == "vibe-pocket.vp")
        }
    }

    @Test("Filename customization round-trips through UserDefaults")
    func customFilenameRoundTrip() {
        sandbox {
            let svc = SyncService()
            svc.customFilename = "team-secrets.vp"
            #expect(svc.customFilename == "team-secrets.vp")
            #expect(UserDefaults.standard.string(forKey: Self.filenameKey) == "team-secrets.vp")
        }
    }

    @Test("Debounce window matches the documented value")
    func debounceWindow() {
        // Should not change without a CHANGELOG entry — sync correctness depends
        // on this being short enough to feel responsive but long enough to
        // coalesce a flurry of edits into one write.
        #expect(SyncService.writeDebounce == 5)
    }
}

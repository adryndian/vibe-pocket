//  ClipboardServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.

import Testing
import Foundation
@testable import VibePocket

#if os(macOS)
import AppKit
typealias PlatformPasteboard = NSPasteboard
#else
import UIKit
typealias PlatformPasteboard = UIPasteboard
#endif

@Suite("ClipboardService", .serialized)
@MainActor
struct ClipboardServiceTests {

    private func currentClipboard() -> String? {
        #if os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #else
        return UIPasteboard.general.string
        #endif
    }

    @Test("copySecret writes the value to the system clipboard")
    func copyWrites() {
        let svc = ClipboardService()
        let unique = "vp-test-\(UUID().uuidString)"
        svc.copySecret(unique, autoClear: 60)
        #expect(currentClipboard() == unique)
        // Restore some neutral clipboard state.
        svc.clearNow()
    }

    @Test("clearNow wipes the clipboard immediately")
    func clearNowWipes() {
        let svc = ClipboardService()
        svc.copySecret("temp-secret", autoClear: 60)
        svc.clearNow()
        #expect(currentClipboard() != "temp-secret")
    }

    @Test("Auto-clear fires after the configured interval")
    func autoClearAfterInterval() async {
        let svc = ClipboardService()
        let unique = "vp-autoclear-\(UUID().uuidString)"
        svc.copySecret(unique, autoClear: 0.2)

        #expect(currentClipboard() == unique)

        // Wait a bit longer than the auto-clear interval.
        try? await Task.sleep(nanoseconds: 600_000_000)
        #expect(currentClipboard() != unique)
    }

    @Test("If user overwrites clipboard, auto-clear does NOT touch their value")
    func autoClearRespectsUserOverwrite() async {
        let svc = ClipboardService()
        svc.copySecret("from-vp", autoClear: 0.2)

        // Simulate the user copying something else.
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("user-typed-this", forType: .string)
        #else
        UIPasteboard.general.string = "user-typed-this"
        #endif

        try? await Task.sleep(nanoseconds: 600_000_000)
        #expect(currentClipboard() == "user-typed-this")
    }
}

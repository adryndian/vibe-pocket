//  ClipboardService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Wraps NSPasteboard / UIPasteboard with an auto-clear timer. Per rules.md §E.7
//  the clipboard must be cleared 60 seconds after writing a secret, but only if
//  the user hasn't overwritten it themselves in the meantime.

import Foundation
import Observation

#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class ClipboardService {

    static let defaultAutoClear: TimeInterval = 60

    /// Active auto-clear task — cancelled on subsequent copies.
    private var clearTask: Task<Void, Never>?

    /// Marker we use to detect whether the user has overwritten our copy.
    private var lastWrittenMarker: String?

    func copySecret(_ value: String, autoClear: TimeInterval = defaultAutoClear) {
        write(value)
        lastWrittenMarker = value
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(autoClear * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.clearIfStillOurs()
        }
    }

    func clearNow() {
        clearTask?.cancel()
        clearTask = nil
        lastWrittenMarker = nil
        clear()
    }

    private func clearIfStillOurs() {
        guard let marker = lastWrittenMarker, currentString == marker else { return }
        clear()
        lastWrittenMarker = nil
    }

    // MARK: - Platform shims

    private var currentString: String? {
        #if os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #else
        return UIPasteboard.general.string
        #endif
    }

    private func write(_ value: String) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        #else
        UIPasteboard.general.string = value
        #endif
    }

    private func clear() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        #else
        UIPasteboard.general.items = []
        #endif
    }
}

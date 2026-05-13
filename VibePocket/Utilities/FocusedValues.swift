//  FocusedValues.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Bridges the active window's actions/selection to top-level `Commands` so
//  the Mac menu bar (and keyboard shortcuts) can drive them.

import SwiftUI

// MARK: - Action bag
//
// We pass closures (instead of view state) because Commands live outside the
// view hierarchy and can't easily read SwiftData @Query results.

struct VaultActions {
    var newProject: () -> Void = { }
    var newKey: () -> Void = { }
    var focusSearch: () -> Void = { }
    var openSettings: () -> Void = { }
    var lockNow: () -> Void = { }
    var copySelectedValue: (() -> Void)? = nil
    var editSelected: (() -> Void)? = nil
    var deleteSelected: (() -> Void)? = nil
    var duplicateSelected: (() -> Void)? = nil
}

private struct VaultActionsKey: FocusedValueKey {
    typealias Value = VaultActions
}

extension FocusedValues {
    var vaultActions: VaultActions? {
        get { self[VaultActionsKey.self] }
        set { self[VaultActionsKey.self] = newValue }
    }
}

//  VaultCommands.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

/// Top-level `Commands` block injected by `VibePocketApp`. Reads the focused
/// `VaultActions` from the active scene to dispatch menu / shortcut events.
struct VaultCommands: Commands {

    @FocusedValue(\.vaultActions) private var actions
    var lockHandler: () -> Void

    var body: some Commands {
        // Remove the default "New" command — we replace it with our own.
        CommandGroup(replacing: .newItem) {
            Button("New Project") { actions?.newProject() }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(actions == nil)

            Button("New Key") { actions?.newKey() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(actions == nil)
        }

        CommandGroup(after: .toolbar) {
            Button("Find") { actions?.focusSearch() }
                .keyboardShortcut("f", modifiers: [.command])
                .disabled(actions == nil)
        }

        CommandMenu("Key") {
            Button("Copy Value") { actions?.copySelectedValue?() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(actions?.copySelectedValue == nil)

            Button("Edit Key") { actions?.editSelected?() }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(actions?.editSelected == nil)

            Button("Duplicate") { actions?.duplicateSelected?() }
                .keyboardShortcut("d", modifiers: [.command])
                .disabled(actions?.duplicateSelected == nil)

            Divider()

            Button("Delete", role: .destructive) { actions?.deleteSelected?() }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(actions?.deleteSelected == nil)
        }

        CommandGroup(after: .appInfo) {
            Button("Lock Vibe Pocket", action: lockHandler)
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }
}

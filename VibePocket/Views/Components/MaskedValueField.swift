//  MaskedValueField.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Displays a secret as masked dots by default, with a reveal toggle that
//  auto-hides after 30s (rules.md §E.9) and a copy button that triggers
//  ClipboardService's 60s auto-clear (rules.md §E.7).

import SwiftUI

struct MaskedValueField: View {

    /// Plaintext secret. Only pass already-decrypted strings here; the value
    /// will be displayed in the UI when revealed.
    let plaintext: String

    /// Optional click handler when copy succeeds — useful for parent toast.
    var onCopy: (() -> Void)? = nil

    @Environment(ClipboardService.self) private var clipboard
    @State private var isRevealed = false
    @State private var autoHideTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            valueDisplay
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 12) {
                Button {
                    toggleReveal()
                } label: {
                    Label(isRevealed ? "Hide" : "Reveal",
                          systemImage: isRevealed ? "eye.slash" : "eye")
                }
                .buttonStyle(.bordered)

                Button {
                    clipboard.copySecret(plaintext)
                    onCopy?()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)

                if isRevealed {
                    Text("auto-hides in 30s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onDisappear { cancelAutoHide(); isRevealed = false }
    }

    @ViewBuilder
    private var valueDisplay: some View {
        if isRevealed {
            Text(plaintext)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        } else {
            Text(String(repeating: "•", count: min(max(plaintext.count, 8), 32)))
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private func toggleReveal() {
        isRevealed.toggle()
        cancelAutoHide()
        if isRevealed {
            autoHideTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                isRevealed = false
            }
        }
    }

    private func cancelAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = nil
    }
}

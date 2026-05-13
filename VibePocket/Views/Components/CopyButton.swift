//  CopyButton.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct CopyButton: View {
    let value: String
    var label: String = "Copy"
    var systemImage: String = "doc.on.doc"

    @Environment(ClipboardService.self) private var clipboard
    @State private var didCopy = false

    var body: some View {
        Button {
            clipboard.copySecret(value)
            withAnimation { didCopy = true }
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                withAnimation { didCopy = false }
            }
        } label: {
            Label(didCopy ? "Copied!" : label,
                  systemImage: didCopy ? "checkmark" : systemImage)
        }
        .buttonStyle(.bordered)
    }
}

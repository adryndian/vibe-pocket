//  ViewModifiers.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

extension View {
    /// Cross-platform shim — applies `.textInputAutocapitalization(.never)` and
    /// `.autocorrectionDisabled()` on iOS, and just disables autocorrection on macOS.
    @ViewBuilder
    func noAutocapitalization() -> some View {
        #if os(iOS) || targetEnvironment(macCatalyst)
        self
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
        #else
        self.autocorrectionDisabled(true)
        #endif
    }

    /// Adds a VSCode-style vertical guide line on the leading edge of the row,
    /// used to visualize tree hierarchy in the sidebar. Multiple sibling rows
    /// stack their lines at the same x-position so they read as one continuous
    /// line.
    func treeIndentLine(
        color: Color = .secondary.opacity(0.30),
        width: CGFloat = 1,
        gap: CGFloat = 10
    ) -> some View {
        modifier(TreeIndentLineModifier(color: color, width: width, gap: gap))
    }
}

private struct TreeIndentLineModifier: ViewModifier {
    let color: Color
    let width: CGFloat
    let gap: CGFloat

    func body(content: Content) -> some View {
        HStack(spacing: gap) {
            Rectangle()
                .fill(color)
                .frame(width: width)
                // Negative vertical padding extends the line slightly past the
                // row bounds so adjacent rows visually connect into one line.
                .padding(.vertical, -4)
            content
        }
    }
}

//  EmptyStateView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct EmptyStateView: View {
    var systemImage: String = "key.viewfinder"
    var title: String = "Select a key"
    var subtitle: String = "Pick a project or key from the sidebar, or create a new one."

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(subtitle)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

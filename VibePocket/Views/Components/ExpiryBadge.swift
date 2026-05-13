//  ExpiryBadge.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct ExpiryBadge: View {
    let key: APIKey

    var body: some View {
        switch key.expirySeverity {
        case .none:
            EmptyView()
        case .warning:
            badge(systemImage: "clock.fill", tint: .yellow, label: shortLabel)
        case .danger:
            badge(systemImage: "exclamationmark.triangle.fill", tint: .red, label: shortLabel)
        case .expired:
            badge(systemImage: "xmark.octagon.fill", tint: .red, label: "expired")
        }
    }

    private var shortLabel: String {
        guard let days = key.daysUntilExpiry else { return "" }
        if days == 0 { return "today" }
        if days == 1 { return "1d" }
        return "\(days)d"
    }

    private func badge(systemImage: String, tint: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(label)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(tint)
    }
}

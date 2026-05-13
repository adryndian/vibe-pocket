//  EnvironmentBadge.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct EnvironmentBadge: View {
    let environment: KeyEnvironment
    /// Optional override for the label text. When set, this is shown
    /// instead of `environment.shortLabel`. The tint color is still derived
    /// from the environment so the badge stays visually consistent with
    /// the four built-in cases.
    var labelOverride: String? = nil

    var body: some View {
        Text(labelOverride ?? environment.shortLabel)
            .font(.caption2.weight(.semibold))
            .textCase(.lowercase)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(environment.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(environment.tint)
    }
}

extension EnvironmentBadge {
    /// Convenience initializer for an APIKey: picks the right label/tint
    /// based on `environmentDisplayLabel`.
    init(key: APIKey) {
        self.environment = key.environment
        self.labelOverride = key.environmentDisplayLabel
    }
}

#Preview {
    HStack {
        ForEach(KeyEnvironment.allCases) { env in
            EnvironmentBadge(environment: env)
        }
    }
    .padding()
}

//  EnvironmentBadge.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

struct EnvironmentBadge: View {
    let environment: KeyEnvironment

    var body: some View {
        Text(environment.shortLabel)
            .font(.caption2.weight(.semibold))
            .textCase(.lowercase)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(environment.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(environment.tint)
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

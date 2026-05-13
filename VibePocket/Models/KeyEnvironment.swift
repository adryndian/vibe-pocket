//  KeyEnvironment.swift
//  Vibe Pocket — Licensed under the MIT License.

import Foundation
import SwiftUI

/// Environment label for an API key.
///
/// We name this `KeyEnvironment` (not `Environment`) to avoid collision with
/// SwiftUI's `EnvironmentValues` / `@Environment` property wrapper.
enum KeyEnvironment: String, Codable, CaseIterable, Identifiable, Sendable {
    case dev = "dev"
    case staging = "staging"
    case prod = "prod"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dev: return "Development"
        case .staging: return "Staging"
        case .prod: return "Production"
        case .custom: return "Custom"
        }
    }

    var shortLabel: String {
        switch self {
        case .dev: return "dev"
        case .staging: return "staging"
        case .prod: return "prod"
        case .custom: return "custom"
        }
    }

    /// Tint color for badge — see PRD §8.3 / rules.md §I.
    var tint: Color {
        switch self {
        case .dev: return .blue
        case .staging: return .orange
        case .prod: return .red
        case .custom: return .gray
        }
    }
}

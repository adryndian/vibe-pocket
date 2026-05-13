//  Project.swift
//  Vibe Pocket — Licensed under the MIT License.

import Foundation
import SwiftData

/// A logical grouping of API keys (e.g. "Project Alpha", "Personal", "Side Hustle").
///
/// Visual identity is user-defined via an SF Symbol name + a hex color.
@Model
final class Project {
    @Attribute(.unique) var id: UUID
    var name: String
    /// SF Symbol name, e.g. `"folder.fill"`, `"globe"`, `"server.rack"`.
    var sfSymbol: String
    /// Hex color string with leading `#`, e.g. `"#FF6B6B"`.
    var colorHex: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \APIKey.project)
    var keys: [APIKey] = []

    /// Back-reference to the parent profile. Optional so SwiftData lightweight
    /// migration accepts existing rows — they get assigned to a default
    /// profile at app launch via `ProfileService.ensureDefaultProfile`.
    var profile: Profile?

    init(
        id: UUID = UUID(),
        name: String,
        sfSymbol: String = "folder.fill",
        colorHex: String = "#007AFF",
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        profile: Profile? = nil
    ) {
        self.id = id
        self.name = name
        self.sfSymbol = sfSymbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.profile = profile
    }
}

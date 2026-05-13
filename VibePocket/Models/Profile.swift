//  Profile.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  A top-level grouping above Project. Lets the user run multiple independent
//  "vaults within the vault" — e.g. Personal / Work / Side Hustle — under a
//  single master password.

import Foundation
import SwiftData

@Model
final class Profile {
    @Attribute(.unique) var id: UUID
    var name: String
    /// SF Symbol name, e.g. `"person.fill"`, `"briefcase.fill"`.
    var sfSymbol: String
    /// Hex color with leading `#`.
    var colorHex: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Project.profile)
    var projects: [Project] = []

    init(
        id: UUID = UUID(),
        name: String,
        sfSymbol: String = "person.crop.circle.fill",
        colorHex: String = "#007AFF",
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.sfSymbol = sfSymbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

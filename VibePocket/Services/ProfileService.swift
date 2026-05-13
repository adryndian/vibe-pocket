//  ProfileService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Owns the "active profile" selection (persisted in UserDefaults) and runs
//  the one-time migration that backfills a default profile for users who
//  upgraded from a version that didn't have profiles yet.

import Foundation
import SwiftData
import Observation
import os

@MainActor
@Observable
final class ProfileService {

    private static let activeKey = "profile.activeID"

    /// UUID of the currently selected profile. `nil` until `activate` is called
    /// for the first time after launch.
    private(set) var activeProfileID: UUID?

    private let logger = Logger(subsystem: "com.vibepocket.app", category: "profile")

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.activeKey),
           let uuid = UUID(uuidString: raw) {
            activeProfileID = uuid
        }
    }

    // MARK: - Migration

    /// Guarantees that:
    /// 1. At least one `Profile` exists (creates "Personal" otherwise).
    /// 2. Every `Project` belongs to some profile (orphans go into the first
    ///    profile, sorted by sortOrder).
    /// 3. `activeProfileID` points at a profile that actually exists.
    func bootstrap(in context: ModelContext) {
        let allProfiles = (try? context.fetch(profileDescriptor())) ?? []
        let defaultProfile: Profile
        if let first = allProfiles.first {
            defaultProfile = first
        } else {
            defaultProfile = Profile(
                name: "Personal",
                sfSymbol: "person.crop.circle.fill",
                colorHex: "#339AF0",
                sortOrder: 0
            )
            context.insert(defaultProfile)
            logger.info("Created default Personal profile.")
        }

        // Re-home any orphaned projects.
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        var rehomed = 0
        for project in projects where project.profile == nil {
            project.profile = defaultProfile
            rehomed += 1
        }
        if rehomed > 0 {
            logger.info("Re-homed \(rehomed) orphan project(s) into default profile.")
        }

        try? context.save()

        // Ensure activeProfileID points at something real.
        let validIDs = Set(((try? context.fetch(profileDescriptor())) ?? []).map(\.id))
        if let current = activeProfileID, validIDs.contains(current) {
            // OK
        } else {
            activate(defaultProfile.id)
        }
    }

    // MARK: - Active profile

    func activate(_ id: UUID) {
        activeProfileID = id
        UserDefaults.standard.set(id.uuidString, forKey: Self.activeKey)
    }

    /// Convenience — fetch the currently active profile.
    func currentProfile(in context: ModelContext) -> Profile? {
        guard let id = activeProfileID else { return nil }
        let descriptor = FetchDescriptor<Profile>(
            predicate: #Predicate { $0.id == id }
        )
        return try? context.fetch(descriptor).first
    }

    // MARK: - CRUD

    @discardableResult
    func createProfile(
        name: String,
        sfSymbol: String,
        colorHex: String,
        in context: ModelContext
    ) -> Profile {
        let nextOrder = (try? context.fetch(profileDescriptor()).count) ?? 0
        let profile = Profile(
            name: name,
            sfSymbol: sfSymbol,
            colorHex: colorHex,
            sortOrder: nextOrder
        )
        context.insert(profile)
        try? context.save()
        activate(profile.id)
        return profile
    }

    func update(
        _ profile: Profile,
        name: String,
        sfSymbol: String,
        colorHex: String,
        in context: ModelContext
    ) {
        profile.name = name
        profile.sfSymbol = sfSymbol
        profile.colorHex = colorHex
        profile.updatedAt = .now
        try? context.save()
    }

    /// Delete a profile and all its projects/keys. Refuses to delete the
    /// last remaining profile.
    func delete(_ profile: Profile, in context: ModelContext) -> Bool {
        let all = (try? context.fetch(profileDescriptor())) ?? []
        guard all.count > 1 else { return false }

        let wasActive = profile.id == activeProfileID
        context.delete(profile)
        try? context.save()

        if wasActive, let next = (try? context.fetch(profileDescriptor()).first) {
            activate(next.id)
        }
        return true
    }

    func reorder(_ profiles: [Profile], in context: ModelContext) {
        for (i, p) in profiles.enumerated() {
            p.sortOrder = i
            p.updatedAt = .now
        }
        try? context.save()
    }

    // MARK: - Helpers

    func profileDescriptor() -> FetchDescriptor<Profile> {
        FetchDescriptor<Profile>(
            sortBy: [SortDescriptor(\Profile.sortOrder), SortDescriptor(\Profile.name)]
        )
    }
}

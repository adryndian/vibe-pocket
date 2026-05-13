//  ProfileTabsView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Horizontal tab bar at the top of the sidebar that lets the user switch
//  between profiles. Active tab is highlighted with the profile's color.

import SwiftUI
import SwiftData

struct ProfileTabsView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(ProfileService.self) private var profileService

    @Query(sort: [SortDescriptor(\Profile.sortOrder), SortDescriptor(\Profile.name)])
    private var profiles: [Profile]

    @State private var showingNewProfile = false
    @State private var editingProfile: Profile?
    @State private var pendingDelete: Profile?
    @State private var deleteError: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(profiles) { profile in
                        tab(for: profile)
                    }
                    addButton
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .background(.thinMaterial)
            Divider()
        }
        .sheet(isPresented: $showingNewProfile) {
            ProfileFormView()
        }
        .sheet(item: $editingProfile) { profile in
            ProfileFormView(editing: profile)
        }
        .confirmationDialog(
            "Delete profile \"\(pendingDelete?.name ?? "")\"?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { profile in
            Button("Delete profile and all its data", role: .destructive) {
                performDelete(profile)
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { profile in
            Text("This deletes \(profile.projects.count) project(s) and every API key inside them. This cannot be undone.")
        }
        .alert(
            "Couldn't delete",
            isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )
        ) {
            Button("OK") { }
        } message: {
            Text(deleteError ?? "")
        }
    }

    // MARK: - Tab UI

    @ViewBuilder
    private func tab(for profile: Profile) -> some View {
        let isActive = profile.id == profileService.activeProfileID
        let accent = Color(hex: profile.colorHex)
        Button {
            profileService.activate(profile.id)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: profile.sfSymbol)
                    .foregroundStyle(isActive ? Color.white : accent)
                Text(profile.name)
                    .lineLimit(1)
                    .foregroundStyle(isActive ? Color.white : Color.primary)
            }
            .font(.subheadline.weight(isActive ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isActive ? accent : accent.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(accent.opacity(isActive ? 0 : 0.30), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rename / edit") {
                editingProfile = profile
            }
            Divider()
            Button("Delete profile", role: .destructive) {
                pendingDelete = profile
            }
            .disabled(profiles.count <= 1)
        }
    }

    private var addButton: some View {
        Button {
            showingNewProfile = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                Text("New").font(.subheadline)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("New Profile")
    }

    // MARK: - Delete

    private func performDelete(_ profile: Profile) {
        let didDelete = profileService.delete(profile, in: modelContext)
        if !didDelete {
            deleteError = "You can't delete the last profile. Create another profile first."
        }
        pendingDelete = nil
    }
}

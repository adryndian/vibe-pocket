//  SidebarView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Tree-style sidebar: each project expands to reveal its keys. Implements
//  search, "+ New Project", and selection binding to the detail panel.

import SwiftUI
import SwiftData

struct SidebarView: View {

    @Binding var selectedKey: APIKey?
    @Binding var searchText: String
    @Binding var showingNewProject: Bool
    @Binding var showingNewKey: Bool
    @Binding var searchFocused: Bool

    @Query(sort: [SortDescriptor(\Project.sortOrder), SortDescriptor(\Project.name)])
    private var allProjects: [Project]

    @Environment(\.modelContext) private var modelContext
    @Environment(ProfileService.self) private var profileService
    @Environment(AuthService.self) private var auth
    @Environment(ClipboardService.self) private var clipboard

    private let encryption = EncryptionService()

    /// Projects belonging to the currently active profile (filtered in-memory
    /// because SwiftData @Query doesn't take a binding-based predicate).
    private var projects: [Project] {
        guard let activeID = profileService.activeProfileID else { return allProjects }
        return allProjects.filter { $0.profile?.id == activeID }
    }

    @State private var expandedProjectIDs: Set<UUID> = []
    @State private var editingProject: Project?
    @State private var editingKey: APIKey?
    @State private var showDeleteConfirmation: PendingDelete?

    var body: some View {
        VStack(spacing: 0) {
            projectList
            Divider()
            footerBar
        }
        .sheet(item: $editingProject) { project in
            ProjectFormView(editing: project)
        }
        .sheet(item: $editingKey) { key in
            KeyFormView(project: key.project, editing: key)
        }
        .confirmationDialog(
            "Delete?",
            isPresented: Binding(
                get: { showDeleteConfirmation != nil },
                set: { if !$0 { showDeleteConfirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: showDeleteConfirmation
        ) { pending in
            Button("Delete \(pending.label)", role: .destructive) {
                performDelete(pending)
            }
            Button("Cancel", role: .cancel) { }
        } message: { pending in
            Text(pending.message)
        }
    }

    @ViewBuilder
    private var projectList: some View {
        let list = List(selection: $selectedKey) {
            ForEach(filteredProjects) { project in
                projectSection(project)
            }
            .onMove { source, destination in
                guard searchText.isEmpty else { return }
                moveProjects(from: source, to: destination)
            }
        }
        .searchable(text: $searchText, prompt: "Search keys")

        #if os(macOS)
        list.listStyle(.sidebar)
        #else
        list
        #endif
    }

    @ViewBuilder
    private var footerBar: some View {
        HStack {
            Button {
                showingNewProject = true
            } label: {
                Label("New Project", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("n", modifiers: [.command])
            Spacer()
        }
        .padding(8)
    }

    // MARK: - Filter

    private var filteredProjects: [Project] {
        guard !searchText.isEmpty else { return projects }
        let needle = searchText.lowercased()
        return projects.compactMap { project in
            let nameMatches = project.name.lowercased().contains(needle)
            let matchedKeys = project.keys.filter { $0.name.lowercased().contains(needle) }
            if nameMatches || !matchedKeys.isEmpty {
                return project
            }
            return nil
        }
    }

    private func keys(for project: Project) -> [APIKey] {
        let sorted = project.keys.sorted { $0.sortOrder < $1.sortOrder }
        guard !searchText.isEmpty else { return sorted }
        let needle = searchText.lowercased()
        if project.name.lowercased().contains(needle) { return sorted }
        return sorted.filter { $0.name.lowercased().contains(needle) }
    }

    // MARK: - Rows

    @ViewBuilder
    private func projectSection(_ project: Project) -> some View {
        DisclosureGroup(
            isExpanded: bindingForExpansion(project.id),
            content: {
                ForEach(keys(for: project)) { key in
                    keyRow(key)
                        .treeIndentLine()
                        .tag(key)
                }
                .onMove { source, destination in
                    moveKeys(in: project, from: source, to: destination)
                }
                Button {
                    selectedKey = nil
                    showingNewKey = true
                    NewKeyContext.shared.project = project
                } label: {
                    Label("New Key", systemImage: "plus")
                        .font(.subheadline)
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.borderless)
                .treeIndentLine()
            },
            label: {
                projectRow(project)
            }
        )
    }

    @ViewBuilder
    private func projectRow(_ project: Project) -> some View {
        HStack {
            Image(systemName: project.sfSymbol)
                .foregroundStyle(Color(hex: project.colorHex))
            Text(project.name)
                .lineLimit(1)
            Spacer()
            Text("\(project.keys.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("Edit Project") { editingProject = project }
            Button("New Key") {
                NewKeyContext.shared.project = project
                showingNewKey = true
            }
            Button("Duplicate Project") {
                DuplicateService.duplicate(project, in: modelContext)
            }
            Divider()
            Button("Delete Project", role: .destructive) {
                showDeleteConfirmation = .project(project)
            }
        }
    }

    @ViewBuilder
    private func keyRow(_ key: APIKey) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "key.fill")
                .foregroundStyle(Color(hex: key.project?.colorHex ?? "#999999"))
            VStack(alignment: .leading, spacing: 1) {
                Text(key.name)
                    .lineLimit(1)
                if let subtitle = keySubtitle(key) {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            ExpiryBadge(key: key)
        }
        .contextMenu {
            Button("Copy Value") { copyValue(of: key) }
                .disabled(auth.vaultKey == nil)
            Divider()
            Button("Edit Key") { editingKey = key }
            Button("Duplicate Key") {
                let copy = DuplicateService.duplicate(key, in: modelContext)
                selectedKey = copy
            }
            Divider()
            Button("Delete Key", role: .destructive) {
                showDeleteConfirmation = .key(key)
            }
        }
    }

    /// Decrypt a key's value with the in-memory vault key and push it to the
    /// system clipboard via `ClipboardService` (which auto-clears after 60s).
    /// Used by the sidebar context menu's "Copy Value" entry.
    private func copyValue(of key: APIKey) {
        guard let vaultKey = auth.vaultKey else { return }
        let sealed = SealedValue(
            ciphertext: key.encryptedValue,
            nonce: key.nonce,
            tag: key.tag
        )
        if let plaintext = try? encryption.decrypt(sealed, using: vaultKey) {
            clipboard.copySecret(plaintext)
        }
    }

    /// Subtitle line shown under the key name in the sidebar — combines
    /// provider + account email if either is set. `nil` if neither is set.
    private func keySubtitle(_ key: APIKey) -> String? {
        let provider = (key.provider ?? "").trimmingCharacters(in: .whitespaces)
        let email = (key.accountEmail ?? "").trimmingCharacters(in: .whitespaces)
        switch (provider.isEmpty, email.isEmpty) {
        case (false, false): return "\(provider) · \(email)"
        case (false, true):  return provider
        case (true,  false): return email
        case (true,  true):  return nil
        }
    }

    // MARK: - Reorder

    private func moveProjects(from source: IndexSet, to destination: Int) {
        var working = filteredProjects
        working.move(fromOffsets: source, toOffset: destination)
        for (index, project) in working.enumerated() {
            project.sortOrder = index
            project.updatedAt = .now
        }
        try? modelContext.save()
    }

    private func moveKeys(in project: Project, from source: IndexSet, to destination: Int) {
        var working = keys(for: project)
        working.move(fromOffsets: source, toOffset: destination)
        for (index, key) in working.enumerated() {
            key.sortOrder = index
            key.updatedAt = .now
        }
        try? modelContext.save()
    }

    // MARK: - Expansion

    private func bindingForExpansion(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { expandedProjectIDs.contains(id) || !searchText.isEmpty },
            set: { newValue in
                if newValue { expandedProjectIDs.insert(id) }
                else { expandedProjectIDs.remove(id) }
            }
        )
    }

    // MARK: - Delete

    enum PendingDelete: Identifiable {
        case project(Project)
        case key(APIKey)
        var id: UUID {
            switch self {
            case .project(let p): return p.id
            case .key(let k): return k.id
            }
        }
        var label: String {
            switch self {
            case .project(let p): return "\"\(p.name)\""
            case .key(let k): return "\"\(k.name)\""
            }
        }
        var message: String {
            switch self {
            case .project: return "This will permanently delete the project and all keys inside it."
            case .key:     return "This will permanently delete the key. This cannot be undone."
            }
        }
    }

    private func performDelete(_ pending: PendingDelete) {
        switch pending {
        case .project(let p):
            if selectedKey?.project?.id == p.id { selectedKey = nil }
            modelContext.delete(p)
        case .key(let k):
            if selectedKey?.id == k.id { selectedKey = nil }
            modelContext.delete(k)
        }
        try? modelContext.save()
        showDeleteConfirmation = nil
    }
}

// MARK: - New-key context passthrough
//
// SwiftUI sheets can't easily pass a project parameter from a sidebar action
// up to the root, so we use a small `@Observable` singleton.

@MainActor
@Observable
final class NewKeyContext {
    @MainActor static let shared = NewKeyContext()
    var project: Project?
    private init() {}
}

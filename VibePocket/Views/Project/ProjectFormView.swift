//  ProjectFormView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Add / Edit project form. Reused for both create and update flows.

import SwiftUI
import SwiftData

struct ProjectFormView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(ProfileService.self) private var profileService

    /// `nil` → create mode. Non-nil → edit mode.
    var editing: Project?

    @State private var name: String = ""
    @State private var symbol: String = "folder.fill"
    @State private var colorHex: String = ProjectPalette.presets.first ?? "#339AF0"
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Personal, Project Alpha", text: $name)
                }

                Section {
                    IconColorPickerView(symbol: $symbol, colorHex: $colorHex)
                } header: {
                    Text("Appearance")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(editing == nil ? "New Project" : "Edit Project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Create" : "Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: hydrate)
        }
        .frame(minWidth: 420, minHeight: 480)
    }

    private func hydrate() {
        guard let editing else { return }
        name = editing.name
        symbol = editing.sfSymbol
        colorHex = editing.colorHex
    }

    private func save() {
        do {
            if let editing {
                editing.name = name
                editing.sfSymbol = symbol
                editing.colorHex = colorHex
                editing.updatedAt = .now
            } else {
                let project = Project(
                    name: name,
                    sfSymbol: symbol,
                    colorHex: colorHex,
                    sortOrder: nextSortOrder(),
                    profile: profileService.currentProfile(in: modelContext)
                )
                modelContext.insert(project)
            }
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func nextSortOrder() -> Int {
        let descriptor = FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortOrder, order: .reverse)])
        let count = (try? modelContext.fetch(descriptor).first?.sortOrder) ?? -1
        return count + 1
    }
}

//  ProfileFormView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI
import SwiftData

struct ProfileFormView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(ProfileService.self) private var profileService

    /// `nil` → create mode.
    var editing: Profile?

    @State private var name: String = ""
    @State private var symbol: String = "person.crop.circle.fill"
    @State private var colorHex: String = ProjectPalette.presets.first ?? "#339AF0"

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Personal, Work, Side Project", text: $name)
                }
                Section("Appearance") {
                    IconColorPickerView(symbol: $symbol, colorHex: $colorHex)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(editing == nil ? "New Profile" : "Edit Profile")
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
        .frame(minWidth: 420, minHeight: 460)
    }

    private func hydrate() {
        guard let editing else { return }
        name = editing.name
        symbol = editing.sfSymbol
        colorHex = editing.colorHex
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let editing {
            profileService.update(editing, name: trimmed, sfSymbol: symbol,
                                  colorHex: colorHex, in: modelContext)
        } else {
            profileService.createProfile(name: trimmed, sfSymbol: symbol,
                                         colorHex: colorHex, in: modelContext)
        }
        dismiss()
    }
}

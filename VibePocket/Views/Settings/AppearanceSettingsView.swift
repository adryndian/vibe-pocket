//  AppearanceSettingsView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("appearanceMode") private var modeRaw: String = AppearanceMode.system.rawValue

    var body: some View {
        Form {
            Picker("Color Mode", selection: Binding(
                get: { AppearanceMode(rawValue: modeRaw) ?? .system },
                set: { modeRaw = $0.rawValue }
            )) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
    }
}

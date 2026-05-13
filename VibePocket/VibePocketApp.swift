//  VibePocketApp.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI
import SwiftData

@main
struct VibePocketApp: App {

    @State private var auth = AuthService()
    @State private var clipboard = ClipboardService()
    @State private var backup = BackupService()
    @State private var profileService = ProfileService()
    @State private var sync = SyncService()

    /// SwiftData container — stores Profile + Project + APIKey models locally.
    let modelContainer: ModelContainer = {
        let schema = Schema([Profile.self, Project.self, APIKey.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not initialize ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(auth)
                .environment(clipboard)
                .environment(backup)
                .environment(profileService)
                .environment(sync)
        }
        .modelContainer(modelContainer)
        #if os(macOS)
        .windowStyle(.titleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1200, height: 780)
        .commands {
            VaultCommands(lockHandler: { auth.lock() })
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(auth)
                .environment(backup)
                .environment(profileService)
                .environment(sync)
                .modelContainer(modelContainer)
        }
        #endif
    }
}

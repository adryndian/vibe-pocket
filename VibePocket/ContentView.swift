//  ContentView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Root container. Routes to either onboarding, lock screen, or the main
//  NavigationSplitView depending on `AuthService.state`.

import SwiftUI
import SwiftData

struct ContentView: View {

    @Environment(AuthService.self) private var auth
    @Environment(ClipboardService.self) private var clipboard
    @Environment(BackupService.self) private var backup
    @Environment(ProfileService.self) private var profileService
    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearanceMode") private var appearanceRaw: String = AppearanceMode.system.rawValue
    @AppStorage("autoLockTimer")  private var autoLockRaw: Int = AutoLockTimer.oneMinute.rawValue

    @State private var selectedKey: APIKey?
    @State private var searchText: String = ""
    @State private var showingSettings = false
    @State private var showingNewProject = false
    @State private var showingNewKey = false
    @State private var editingKey: APIKey?
    @State private var searchFocused: Bool = false
    @State private var lockTimerTask: Task<Void, Never>?
    @State private var orphanedKeyCount: Int = 0
    @State private var showingOrphanedAlert: Bool = false

    private let encryption = EncryptionService()

    var body: some View {
        Group {
            switch auth.state {
            case .needsOnboarding:
                PINSetupView()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .locked:
                AuthView()
                    .transition(.opacity)
            case .unlocked:
                mainView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: auth.state)
        .preferredColorScheme(AppearanceMode(rawValue: appearanceRaw)?.colorScheme)
        .onChange(of: scenePhase, initial: false) { _, newPhase in
            handleScenePhase(newPhase)
        }
        .onChange(of: auth.didAutoResetLegacyVault, initial: true) { _, didReset in
            if didReset {
                // Legacy vault key was destroyed — any persisted encrypted data
                // is orphaned. Wipe so the user gets a clean start.
                VaultDataService.wipeAll(in: modelContext)
                auth.acknowledgeLegacyResetHandled()
            }
        }
        .onChange(of: auth.state, initial: false) { _, newState in
            switch newState {
            case .unlocked:
                profileService.bootstrap(in: modelContext)
                checkForOrphanedKeys()
                backup.start(modelContext: modelContext)
                sync.start(modelContext: modelContext)
            case .locked, .needsOnboarding:
                backup.stop()
                sync.stop()
            }
        }
        .onChange(of: profileService.activeProfileID, initial: false) { _, _ in
            // Switching profile invalidates the previous selection — clear it
            // so DetailView doesn't keep displaying a key from another profile.
            selectedKey = nil
        }
        .focusedSceneValue(\.vaultActions, vaultActions)
        .alert(
            "Some keys can't be decrypted",
            isPresented: $showingOrphanedAlert
        ) {
            Button("Delete orphaned keys", role: .destructive) {
                cleanupOrphans()
            }
            Button("Keep", role: .cancel) { }
        } message: {
            Text("\(orphanedKeyCount) key(s) were encrypted with a different vault key (probably from a previous setup) and can no longer be opened. Delete them to clean up?")
        }
    }

    // MARK: - Main

    @ViewBuilder
    private var mainView: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                ProfileTabsView()
                SidebarView(
                    selectedKey: $selectedKey,
                    searchText: $searchText,
                    showingNewProject: $showingNewProject,
                    showingNewKey: $showingNewKey,
                    searchFocused: $searchFocused
                )
            }
            .navigationTitle("Vibe Pocket")
            .toolbar { sidebarToolbar }
            .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        } detail: {
            Group {
                if let key = selectedKey {
                    DetailView(key: key)
                        .id(key.id)
                        .transition(.opacity)
                } else {
                    EmptyStateView()
                }
            }
            .frame(minWidth: 560)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 640)
        .animation(.easeInOut(duration: 0.18), value: selectedKey?.id)
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingNewProject) {
            ProjectFormView()
        }
        .sheet(isPresented: $showingNewKey) {
            KeyFormView(project: NewKeyContext.shared.project)
        }
        .sheet(item: $editingKey) { key in
            KeyFormView(project: key.project, editing: key)
        }
    }

    @ToolbarContentBuilder
    private var sidebarToolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                showingNewProject = true
            } label: {
                Label("New Project", systemImage: "folder.badge.plus")
            }
            .help("New Project (⌘N)")

            Menu {
                Button {
                    auth.lock()
                } label: {
                    Label("Lock Now", systemImage: "lock.fill")
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button {
                    showingSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .keyboardShortcut(",", modifiers: [.command])
            } label: {
                // Use Image directly (not Label) — Label in a toolbar Menu
                // renders with a faint foreground style on macOS Tahoe light
                // mode that becomes nearly invisible. The plain Image inherits
                // the standard toolbar tint.
                Image(systemName: "ellipsis.circle")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.primary)
                    .accessibilityLabel("More")
            }
            .menuIndicator(.hidden)
            .help("More options")
        }
    }

    // MARK: - Actions wired into the menu bar / shortcuts

    private var vaultActions: VaultActions {
        var actions = VaultActions()
        actions.newProject = { showingNewProject = true }
        actions.newKey = { showingNewKey = true }
        actions.focusSearch = { searchFocused = true }
        actions.openSettings = { showingSettings = true }
        actions.lockNow = { auth.lock() }
        if selectedKey != nil {
            actions.copySelectedValue = copySelectedKeyValue
            actions.editSelected = { editingKey = selectedKey }
            actions.deleteSelected = deleteSelectedKey
            actions.duplicateSelected = duplicateSelectedKey
        }
        return actions
    }

    private func copySelectedKeyValue() {
        guard let key = selectedKey, let vaultKey = auth.vaultKey else { return }
        let sealed = SealedValue(
            ciphertext: key.encryptedValue,
            nonce: key.nonce,
            tag: key.tag
        )
        if let plaintext = try? encryption.decrypt(sealed, using: vaultKey) {
            clipboard.copySecret(plaintext)
        }
    }

    private func deleteSelectedKey() {
        guard let key = selectedKey else { return }
        modelContext.delete(key)
        try? modelContext.save()
        selectedKey = nil
    }

    private func duplicateSelectedKey() {
        guard let key = selectedKey else { return }
        let copy = DuplicateService.duplicate(key, in: modelContext)
        selectedKey = copy
    }

    // MARK: - Orphaned key handling

    private func checkForOrphanedKeys() {
        guard let vaultKey = auth.vaultKey else { return }
        let checker = LiveVaultKeyChecker(encryption: encryption, vaultKey: vaultKey)
        let count = VaultDataService.orphanedKeyCount(in: modelContext, vaultKey: checker)
        if count > 0 {
            orphanedKeyCount = count
            showingOrphanedAlert = true
        }
    }

    private func cleanupOrphans() {
        guard let vaultKey = auth.vaultKey else { return }
        let checker = LiveVaultKeyChecker(encryption: encryption, vaultKey: vaultKey)
        let removed = VaultDataService.removeOrphanedKeys(in: modelContext, vaultKey: checker)
        if selectedKey != nil {
            // Selection might point to a removed key — clear to be safe.
            selectedKey = nil
        }
        orphanedKeyCount = 0
        print("[VibePocket] Removed \(removed) orphaned keys.")
    }

    // MARK: - Auto-lock

    private func handleScenePhase(_ phase: ScenePhase) {
        guard auth.state == .unlocked else { return }
        let timer = AutoLockTimer(rawValue: autoLockRaw) ?? .oneMinute
        switch phase {
        case .background, .inactive:
            // Trigger a debounced sync push before we potentially lock — best
            // effort, no-op if sync is disabled or no folder configured.
            sync.scheduleWrite()
            // Per rules.md §E.8: lock immediately on background.
            if timer == .immediate {
                auth.lock()
            } else if timer != .never {
                scheduleLock(after: TimeInterval(timer.rawValue) * 60)
            }
        case .active:
            lockTimerTask?.cancel()
            lockTimerTask = nil
            // Coming back — quick poll for remote changes.
            Task { await sync.checkRemote() }
        @unknown default:
            break
        }
    }

    private func scheduleLock(after seconds: TimeInterval) {
        lockTimerTask?.cancel()
        lockTimerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            auth.lock()
        }
    }
}

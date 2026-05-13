//  SyncSettingsView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#endif

struct SyncSettingsView: View {

    @Environment(SyncService.self) private var sync
    @Environment(\.modelContext) private var modelContext

    @State private var showingFolderPicker = false
    @State private var pendingPullConfirm = false
    @State private var lastResultMessage: String?
    @State private var lastErrorMessage: String?
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                if let path = sync.status.folderDisplayPath {
                    LabeledContent("Folder") {
                        Text(path)
                            .font(.callout.monospaced())
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    HStack {
                        Button("Reveal in Finder") { revealInFinder() }
                        Spacer()
                        Button("Stop syncing", role: .destructive) {
                            sync.clearFolder()
                            sync.stop()
                        }
                    }
                } else {
                    Text("No folder selected. Pick a folder inside iCloud Drive, Dropbox, Google Drive, or any cloud-synced location.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        showingFolderPicker = true
                    } label: {
                        Label("Pick sync folder…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            } header: {
                Text("Sync folder")
            } footer: {
                Text("The encrypted .vp file is written to this folder. Your cloud provider's app (iCloud, Dropbox, etc.) syncs it to your other devices.\n\nVibe Pocket itself never connects to the network.")
                    .font(.caption2)
            }

            if sync.status.folderDisplayPath != nil {
                Section {
                    Toggle("Sync enabled", isOn: Binding(
                        get: { sync.isEnabled },
                        set: { sync.setEnabled($0, modelContext: modelContext) }
                    ))
                    LabeledContent("Filename") {
                        Text(sync.customFilename)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Settings")
                }

                Section {
                    Button {
                        Task { await pushNow() }
                    } label: {
                        HStack {
                            Label("Push now", systemImage: "arrow.up.to.line.compact")
                            Spacer()
                            if isWorking || sync.status.isWriting {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(!sync.isEnabled || isWorking || sync.status.isWriting)

                    Button {
                        Task { await checkRemote() }
                    } label: {
                        Label("Check for changes", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(!sync.isEnabled || isWorking)

                    if sync.status.hasIncomingChanges {
                        Button {
                            pendingPullConfirm = true
                        } label: {
                            Label("Pull remote changes", systemImage: "arrow.down.to.line.compact")
                                .foregroundStyle(.tint)
                        }
                    }
                } header: {
                    Text("Actions")
                } footer: {
                    statusFooter
                }
            }

            if let lastErrorMessage {
                Section {
                    Text(lastErrorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync")
        .fileImporter(
            isPresented: $showingFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { handlePicker($0) }
        .alert(
            "Pull remote changes?",
            isPresented: $pendingPullConfirm
        ) {
            Button("Pull", role: .destructive) {
                Task { await pullNow() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This merges the remote .vp file into your local vault. New items will be added; items already in your vault stay as-is.\n\nNeed a hard reset to remote? Use Settings → Data → Automatic Backups → Restore.")
        }
        .alert(
            "Sync result",
            isPresented: Binding(
                get: { lastResultMessage != nil },
                set: { if !$0 { lastResultMessage = nil } }
            )
        ) {
            Button("OK") { lastResultMessage = nil }
        } message: {
            Text(lastResultMessage ?? "")
        }
    }

    // MARK: - Status footer

    @ViewBuilder
    private var statusFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last = sync.status.lastWrite {
                Text("Last push: \(last.formatted(date: .abbreviated, time: .shortened))")
            } else {
                Text("Never pushed.")
            }
            if let last = sync.status.lastRead {
                Text("Last pull: \(last.formatted(date: .abbreviated, time: .shortened))")
            }
            if sync.status.hasIncomingChanges, let mtime = sync.status.incomingMTime {
                Text("Remote file changed at \(mtime.formatted(date: .abbreviated, time: .shortened)) — review with “Pull remote changes”.")
                    .foregroundStyle(.orange)
            }
            if let err = sync.status.lastError {
                Text(err).foregroundStyle(.red)
            }
        }
        .font(.caption2)
    }

    // MARK: - Actions

    private func handlePicker(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            lastErrorMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                try sync.setFolder(url)
                sync.start(modelContext: modelContext)
                Task { await pushNow() }
                lastResultMessage = "Sync folder set. First push triggered."
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func pushNow() async {
        isWorking = true
        defer { isWorking = false }
        if let url = await sync.writeNow() {
            lastResultMessage = "Pushed to \(url.lastPathComponent)."
        }
    }

    private func checkRemote() async {
        isWorking = true
        defer { isWorking = false }
        await sync.checkRemote()
        if !sync.status.hasIncomingChanges {
            lastResultMessage = "No remote changes."
        }
    }

    private func pullNow() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await sync.pullNow()
            if result.insertedKeys == 0 && result.insertedProjects == 0 {
                lastResultMessage = "Already up to date."
            } else {
                lastResultMessage = "Pulled \(result.insertedProjects) project(s) and \(result.insertedKeys) key(s)."
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func revealInFinder() {
        guard let path = sync.status.folderDisplayPath else { return }
        let url = URL(fileURLWithPath: path)
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([url])
        #endif
    }
}

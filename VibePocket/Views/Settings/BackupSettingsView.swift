//  BackupSettingsView.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Settings UI for the automatic backup feature. Lists existing snapshots in
//  the sandbox container and lets the user restore from any of them.

import SwiftUI
import SwiftData

struct BackupSettingsView: View {

    @Environment(BackupService.self) private var backup
    @Environment(\.modelContext) private var modelContext

    @AppStorage(BackupService.enabledKey) private var enabled: Bool = true
    @AppStorage(BackupService.intervalKey) private var intervalSeconds: Double = BackupService.defaultInterval

    @State private var records: [BackupRecord] = []
    @State private var pendingRestore: BackupRecord?
    @State private var pendingDelete: BackupRecord?
    @State private var error: String?
    @State private var infoMessage: String?
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                Toggle("Automatic backups", isOn: $enabled)
                    .onChange(of: enabled) { _, newValue in
                        backup.setEnabled(newValue, modelContext: modelContext)
                    }

                Picker("Interval", selection: $intervalSeconds) {
                    Text("Every 30 minutes").tag(30.0 * 60)
                    Text("Every hour").tag(60.0 * 60)
                    Text("Every 3 hours").tag(3.0 * 60 * 60)
                    Text("Every 6 hours").tag(6.0 * 60 * 60)
                    Text("Daily").tag(24.0 * 60 * 60)
                }
                .disabled(!enabled)
            } header: {
                Text("Schedule")
            } footer: {
                if let last = backup.lastBackup {
                    Text("Last backup: \(last.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("No backup yet. The first one will run within a minute of unlocking.")
                }
            }

            Section {
                Button {
                    Task { await snapshotNow() }
                } label: {
                    HStack {
                        Label("Back up now", systemImage: "arrow.clockwise.circle")
                        Spacer()
                        if backup.isWriting || isWorking {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(backup.isWriting || isWorking)

                Button {
                    revealInFinder()
                } label: {
                    Label("Show backups folder", systemImage: "folder")
                }
            } header: {
                Text("Manual")
            }

            Section {
                if records.isEmpty {
                    Text("No backups yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(records) { record in
                        backupRow(record)
                    }
                }
            } header: {
                HStack {
                    Text("Restore from a backup")
                    Spacer()
                    Text("\(records.count) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Backups are stored inside the app sandbox at\n~/Library/Containers/com.vibepocket.app/Data/Library/Application Support/Backups/\nRetention: latest \(BackupService.maxHourlySnapshots) hourly + \(BackupService.maxDailySnapshots) daily snapshots.")
                    .font(.caption2)
            }

            if let error {
                Section { Text(error).foregroundStyle(.red).font(.callout) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Backups")
        .task { reload() }
        .onChange(of: backup.lastBackup) { _, _ in reload() }
        .alert(
            "Restore from \(pendingRestore?.filename ?? "")?",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            presenting: pendingRestore
        ) { record in
            Button("Replace all current data", role: .destructive) {
                Task { await performRestore(record) }
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        } message: { record in
            Text("This will erase your current vault and replace it with the contents of this backup (created \(record.createdAt.formatted(date: .abbreviated, time: .shortened))). Your master password and PIN won't change.")
        }
        .alert(
            "Delete \(pendingDelete?.filename ?? "")?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { record in
            Button("Delete", role: .destructive) { performDelete(record) }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { record in
            Text("This permanently deletes the backup file (\(record.formattedSize)).")
        }
        .alert(
            "Done",
            isPresented: Binding(
                get: { infoMessage != nil },
                set: { if !$0 { infoMessage = nil } }
            )
        ) {
            Button("OK") { infoMessage = nil }
        } message: { Text(infoMessage ?? "") }
    }

    // MARK: - Row

    @ViewBuilder
    private func backupRow(_ record: BackupRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.tint)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.body)
                Text("\(record.formattedSize) • \(record.filename)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Restore from this backup", role: .destructive) {
                    pendingRestore = record
                }
                Button("Delete", role: .destructive) {
                    pendingDelete = record
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .contentShape(Rectangle())
    }

    // MARK: - Actions

    private func reload() {
        records = backup.listBackups()
    }

    private func snapshotNow() async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await backup.snapshotNow()
            reload()
            infoMessage = "Backup created."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func performRestore(_ record: BackupRecord) async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try backup.restore(from: record.url, into: modelContext)
            infoMessage = "Restored \(record.filename)."
        } catch {
            self.error = error.localizedDescription
        }
        pendingRestore = nil
    }

    private func performDelete(_ record: BackupRecord) {
        error = nil
        do {
            try backup.deleteBackup(record)
            reload()
        } catch {
            self.error = error.localizedDescription
        }
        pendingDelete = nil
    }

    private func revealInFinder() {
        guard let dir = try? BackupService.backupDirectory() else { return }
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([dir])
        #endif
    }
}

#if os(macOS)
import AppKit
#endif

//  SettingsView.swift
//  Vibe Pocket — Licensed under the MIT License.

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var showingExport = false
    @State private var showingImport = false
    @State private var exportDocument: VPDocument?
    @State private var importError: String?
    @State private var importSuccess: String?

    private let exportService = ExportService()

    var body: some View {
        NavigationStack {
            Form {
                Section("Security") {
                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        Label("Security & Lock", systemImage: "lock.shield")
                    }
                }

                Section("Appearance") {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        Label("Color Mode", systemImage: "paintbrush")
                    }
                }

                Section("Data") {
                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        Label("Automatic Backups", systemImage: "clock.arrow.circlepath")
                    }
                    NavigationLink {
                        SyncSettingsView()
                    } label: {
                        Label("Folder Sync", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button {
                        prepareExport()
                    } label: {
                        Label("Export Data (.vp)", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showingImport = true
                    } label: {
                        Label("Import Data (.vp)", systemImage: "square.and.arrow.down")
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: "1.0.0")
                    Link("GitHub Repository",
                         destination: URL(string: "https://github.com/")!)
                    Text("Vibe Pocket is open source under the MIT License.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $showingExport,
                document: exportDocument,
                contentType: .vibePocket,
                defaultFilename: "vibe-pocket-export"
            ) { result in
                exportDocument = nil
                if case .failure(let error) = result {
                    importError = error.localizedDescription
                }
            }
            .fileImporter(
                isPresented: $showingImport,
                // Accept .vibePocket (registered UTI), .json (loose JSON), and
                // .data as a fallback for files where the system hasn't
                // matched our UTI yet (e.g. files from before this app version
                // installed the UTExportedTypeDeclarations).
                allowedContentTypes: [.vibePocket, .json, .data],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .alert("Import failed",
                   isPresented: Binding(get: { importError != nil },
                                        set: { if !$0 { importError = nil } })) {
                Button("OK") { }
            } message: {
                Text(importError ?? "")
            }
            .alert("Import successful",
                   isPresented: Binding(get: { importSuccess != nil },
                                        set: { if !$0 { importSuccess = nil } })) {
                Button("OK") { }
            } message: {
                Text(importSuccess ?? "")
            }
        }
    }

    // MARK: - Export

    private func prepareExport() {
        do {
            let projects = try modelContext.fetch(FetchDescriptor<Project>())
            // The vault salt is stored in Keychain; embed it for re-import.
            let salt: Data = (try? KeychainHelper.read(account: KeychainHelper.Account.masterPasswordSalt) ?? nil) ?? Data()
            let data = try exportService.encode(projects: projects, salt: salt)
            exportDocument = VPDocument(data: data)
            showingExport = true
        } catch {
            importError = error.localizedDescription
        }
    }

    // MARK: - Import

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = "File picker error: \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else {
                importError = "No file selected."
                return
            }

            // App Sandbox requires us to bracket access with these calls when
            // the URL came from a user-picker outside our container.
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }

            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                importError = "Could not read file at \(url.lastPathComponent): \(error.localizedDescription)"
                return
            }

            guard !data.isEmpty else {
                importError = "Selected file is empty."
                return
            }

            let envelope: ExportEnvelope
            do {
                envelope = try exportService.decode(data)
            } catch let err as ExportError {
                importError = err.errorDescription ?? "Failed to parse \(url.lastPathComponent)."
                return
            } catch {
                importError = "Failed to parse \(url.lastPathComponent): \(error.localizedDescription)"
                return
            }

            let result: ImportResult
            do {
                result = try exportService.apply(envelope: envelope, into: modelContext)
            } catch {
                importError = "Imported envelope but failed to write to vault: \(error.localizedDescription)"
                return
            }

            if result.insertedProjects == 0 && result.insertedKeys == 0 {
                let totalSkipped = result.skippedProjects + result.skippedKeys
                importSuccess = "Nothing new to import — all \(totalSkipped) item(s) were already in your vault.\n\nThis usually means you're importing a backup of data you still have. To restore, use Settings → Data → Automatic Backups → Restore."
            } else {
                var parts: [String] = []
                if result.insertedProjects > 0 {
                    parts.append("\(result.insertedProjects) project(s)")
                }
                if result.insertedKeys > 0 {
                    parts.append("\(result.insertedKeys) key(s)")
                }
                let skippedNote: String
                let totalSkipped = result.skippedProjects + result.skippedKeys
                if totalSkipped > 0 {
                    skippedNote = "\n(\(totalSkipped) duplicate(s) were skipped.)"
                } else {
                    skippedNote = ""
                }
                importSuccess = "Imported \(parts.joined(separator: " and "))." + skippedNote
            }
        }
    }
}

// MARK: - Document & UTType

extension UTType {
    static let vibePocket = UTType(exportedAs: "com.vibepocket.vp")
}

struct VPDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.vibePocket, .json]
    static let writableContentTypes: [UTType] = [.vibePocket]

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

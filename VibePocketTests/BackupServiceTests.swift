//  BackupServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Tests focus on the side-effect-free pieces of the backup pipeline that we
//  can run without a SwiftData container or real filesystem clock — namely
//  the encode → decode round-trip and the BackupRecord parsing logic.
//
//  The hourly timer + Keychain-touching paths are exercised manually in the
//  signed app.

import Testing
import Foundation
@testable import VibePocket

@Suite("BackupService — encoding & filesystem")
@MainActor
struct BackupServiceTests {

    @Test("snapshotNow round-trips: encoded backup decodes to the same projects")
    func roundTripWithSampleProject() throws {
        // We don't go through a SwiftData container here — we use ExportService
        // directly with the same encoder/decoder configuration that BackupService
        // uses. This validates the .vp envelope contract.
        let svc = ExportService()
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })

        let project = Project(name: "Backup Test", sfSymbol: "tray.fill",
                              colorHex: "#22B8CF", sortOrder: 0)
        let key = APIKey(
            name: "Stripe",
            encryptedValue: Data([0x10, 0x20, 0x30, 0x40]),
            nonce: Data((0..<12).map { _ in UInt8.random(in: 0...255) }),
            tag: Data((0..<16).map { _ in UInt8.random(in: 0...255) }),
            environment: .prod,
            project: project
        )
        project.keys = [key]

        let data = try svc.encode(projects: [project], salt: salt)
        let envelope = try svc.decode(data)

        #expect(envelope.projects.count == 1)
        #expect(envelope.projects[0].name == "Backup Test")
        #expect(envelope.projects[0].keys.first?.name == "Stripe")
        #expect(envelope.salt == salt)
    }

    @Test("backupDirectory exists or is creatable")
    func directoryWritable() throws {
        // Should not throw on macOS test environment. The directory may not
        // exist yet — this call creates it.
        let url = try BackupService.backupDirectory()
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        #expect(exists)
        #expect(isDir.boolValue)
    }

    @Test("Default interval is one hour")
    func defaultInterval() {
        // Reset to default by clearing the AppStorage key.
        UserDefaults.standard.removeObject(forKey: BackupService.intervalKey)
        #expect(BackupService.currentInterval == 60 * 60)
    }

    @Test("Custom interval is honored after setInterval")
    func customInterval() {
        let saved = UserDefaults.standard.double(forKey: BackupService.intervalKey)
        defer { UserDefaults.standard.set(saved, forKey: BackupService.intervalKey) }

        BackupService.setInterval(15 * 60)
        #expect(BackupService.currentInterval == 15 * 60)

        BackupService.setInterval(24 * 60 * 60)
        #expect(BackupService.currentInterval == 24 * 60 * 60)
    }

    @Test("BackupRecord size formatting is non-empty")
    func recordFormatting() {
        let record = BackupRecord(
            id: UUID(),
            url: URL(fileURLWithPath: "/tmp/sample.vp"),
            createdAt: .now,
            byteSize: 12_345
        )
        #expect(record.formattedSize.contains("KB") || record.formattedSize.contains("12"))
        #expect(record.filename == "sample.vp")
    }
}

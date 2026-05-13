//  BackupService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  Hourly automatic backups of the SwiftData store as encrypted `.vp` files,
//  stored inside the App Sandbox container so Files.app and Finder can't
//  reach them by accident. The user can list and restore from Settings.
//
//  Retention policy: keep last 24 hourly snapshots + last 7 daily snapshots,
//  so the directory never grows unbounded.

import Foundation
import SwiftData
import Observation
import os

// MARK: - Errors

enum BackupError: Error, LocalizedError {
    case directoryUnavailable
    case fetchFailed(Error)
    case writeFailed(Error)
    case restoreFailed(Error)

    var errorDescription: String? {
        switch self {
        case .directoryUnavailable: return "Could not access the backup directory."
        case .fetchFailed(let e):   return "Could not read vault data: \(e.localizedDescription)"
        case .writeFailed(let e):   return "Could not write backup file: \(e.localizedDescription)"
        case .restoreFailed(let e): return "Restore failed: \(e.localizedDescription)"
        }
    }
}

// MARK: - Backup record

struct BackupRecord: Identifiable, Hashable, Sendable {
    let id: UUID
    let url: URL
    let createdAt: Date
    let byteSize: Int

    var filename: String { url.lastPathComponent }
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .file)
    }
}

// MARK: - Service

/// Manages on-disk encrypted backups + a periodic timer that writes a fresh
/// snapshot every hour while the app is running.
@MainActor
@Observable
final class BackupService {

    // User-tunable settings (persisted via @AppStorage in Settings UI).
    static let intervalKey = "backup.intervalSeconds"
    static let enabledKey = "backup.enabled"
    static let lastBackupKey = "backup.lastTimestamp"

    /// Default interval — 1 hour.
    static let defaultInterval: TimeInterval = 60 * 60
    /// Keep at most this many hourly snapshots.
    static let maxHourlySnapshots = 24
    /// Keep at most this many daily snapshots (the oldest of each day).
    static let maxDailySnapshots = 7

    private(set) var lastBackup: Date?
    private(set) var lastError: String?
    private(set) var isWriting: Bool = false

    private let exportService = ExportService()
    private let logger = Logger(subsystem: "com.vibepocket.app", category: "backup")
    private weak var modelContext: ModelContext?
    private var timerTask: Task<Void, Never>?

    init() {
        if let ts = UserDefaults.standard.object(forKey: Self.lastBackupKey) as? Double {
            lastBackup = Date(timeIntervalSince1970: ts)
        }
    }

    // MARK: - Timer lifecycle

    /// Begin running hourly backups. Safe to call multiple times — restarts
    /// the timer with the latest settings.
    func start(modelContext: ModelContext) {
        self.modelContext = modelContext
        timerTask?.cancel()
        guard isEnabled else { return }
        timerTask = Task { [weak self] in
            await self?.tick(initialDelay: 30)  // give SwiftData a moment to settle
        }
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
    }

    private func tick(initialDelay: TimeInterval) async {
        try? await Task.sleep(nanoseconds: UInt64(initialDelay * 1_000_000_000))
        while !Task.isCancelled {
            await runIfDue()
            let interval = Self.currentInterval
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
    }

    private func runIfDue() async {
        guard isEnabled else { return }
        let interval = Self.currentInterval
        if let last = lastBackup, Date.now.timeIntervalSince(last) < interval - 5 {
            return  // not yet due
        }
        do {
            _ = try await snapshotNow()
        } catch {
            lastError = error.localizedDescription
            logger.error("Auto-backup failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Manual snapshot

    /// Write a fresh backup file and return its URL.
    @discardableResult
    func snapshotNow() async throws -> URL {
        guard let context = modelContext else {
            throw BackupError.directoryUnavailable
        }
        isWriting = true
        defer { isWriting = false }

        // 1. Fetch projects.
        let projects: [Project]
        do {
            projects = try context.fetch(FetchDescriptor<Project>())
        } catch { throw BackupError.fetchFailed(error) }

        // 2. Get vault salt for the .vp envelope (so .vp files imported on
        // another device can re-derive the same key from the master password).
        let salt: Data = (try? KeychainHelper.read(account: KeychainHelper.Account.masterPasswordSalt) ?? nil) ?? Data()

        // 3. Encode and write.
        let data: Data
        do {
            data = try exportService.encode(projects: projects, salt: salt)
        } catch { throw BackupError.writeFailed(error) }

        let dir = try Self.backupDirectory()
        let filename = Self.filename(for: .now)
        let url = dir.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: [.atomic])
        } catch { throw BackupError.writeFailed(error) }

        // 4. Update state + retention.
        lastBackup = .now
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.lastBackupKey)
        lastError = nil
        applyRetention()

        logger.info("Wrote backup \(filename, privacy: .public) (\(data.count) bytes)")
        return url
    }

    // MARK: - Listing

    func listBackups() -> [BackupRecord] {
        guard let dir = try? Self.backupDirectory() else { return [] }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir,
                                                     includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                                     options: [.skipsHiddenFiles]) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "vp" }
            .compactMap { url in
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? Int) ?? 0
                let date = (attrs?[.modificationDate] as? Date) ?? .distantPast
                return BackupRecord(id: UUID(), url: url, createdAt: date, byteSize: size)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - Restore

    /// Replace the entire SwiftData store with the contents of the given
    /// backup file. The vault key in memory is reused — so this only works
    /// while the same master password is in use.
    func restore(from url: URL, into context: ModelContext) throws {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw BackupError.restoreFailed(error) }

        let envelope: ExportEnvelope
        do { envelope = try exportService.decode(data) }
        catch { throw BackupError.restoreFailed(error) }

        // Wipe current store, then import.
        VaultDataService.wipeAll(in: context)
        do {
            try exportService.apply(envelope: envelope, into: context)
        } catch { throw BackupError.restoreFailed(error) }
        logger.info("Restored from \(url.lastPathComponent, privacy: .public)")
    }

    func deleteBackup(_ record: BackupRecord) throws {
        try FileManager.default.removeItem(at: record.url)
    }

    // MARK: - Retention

    private func applyRetention() {
        let all = listBackups()
        guard all.count > Self.maxHourlySnapshots else { return }

        let calendar = Calendar.current
        let recent = Array(all.prefix(Self.maxHourlySnapshots))

        // Group remaining (older) snapshots by day, keep oldest of each day.
        let older = Array(all.dropFirst(Self.maxHourlySnapshots))
        var dailyKept: [BackupRecord] = []
        var seenDays = Set<Date>()
        for record in older {
            let day = calendar.startOfDay(for: record.createdAt)
            if !seenDays.contains(day), dailyKept.count < Self.maxDailySnapshots {
                seenDays.insert(day)
                dailyKept.append(record)
            }
        }

        let keep = Set((recent + dailyKept).map(\.url))
        for record in all where !keep.contains(record.url) {
            try? FileManager.default.removeItem(at: record.url)
            logger.info("Pruned backup \(record.filename, privacy: .public)")
        }
    }

    // MARK: - Settings helpers

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func setEnabled(_ enabled: Bool, modelContext: ModelContext) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if enabled { start(modelContext: modelContext) }
        else { stop() }
    }

    static var currentInterval: TimeInterval {
        let stored = UserDefaults.standard.double(forKey: intervalKey)
        return stored > 0 ? stored : defaultInterval
    }

    static func setInterval(_ seconds: TimeInterval) {
        UserDefaults.standard.set(seconds, forKey: intervalKey)
    }

    // MARK: - Filesystem

    private static func filename(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "auto-\(f.string(from: date)).vp"
    }

    /// `~/Library/Containers/com.vibepocket.app/Data/Library/Application Support/Backups`
    /// inside App Sandbox. Created on demand.
    static func backupDirectory() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = support.appendingPathComponent("Backups", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
}

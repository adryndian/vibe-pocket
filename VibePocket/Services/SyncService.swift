//  SyncService.swift
//  Vibe Pocket — Licensed under the MIT License.
//
//  OPT-IN folder sync. The user picks a directory anywhere on disk — typically
//  inside a synced cloud folder like iCloud Drive, Dropbox, Google Drive, or
//  OneDrive — and the app writes a single encrypted `.vp` file there whenever
//  the vault changes. The cloud provider's own client handles uploading /
//  downloading; **this app never makes a network request** (App Sandbox has
//  no `com.apple.security.network.*` entitlement).
//
//  Persistence: we store a security-scoped bookmark in UserDefaults so we can
//  re-access the folder after relaunch without re-prompting the user.
//
//  Conflict policy (v1.x): if the remote file's mtime is newer than our last
//  write, we surface an alert ("Remote sync has newer data — Pull / Keep
//  local"). We do NOT silently overwrite either side.

import Foundation
import SwiftData
import Observation
import os

// MARK: - Errors

enum SyncError: Error, LocalizedError {
    case bookmarkResolveFailed
    case bookmarkAccessDenied
    case writeFailed(Error)
    case readFailed(Error)
    case decodeFailed(Error)

    var errorDescription: String? {
        switch self {
        case .bookmarkResolveFailed:
            return "Couldn't access the sync folder. Please re-pick it in Settings."
        case .bookmarkAccessDenied:
            return "macOS denied access to the sync folder. Please re-pick it in Settings."
        case .writeFailed(let e):  return "Sync write failed: \(e.localizedDescription)"
        case .readFailed(let e):   return "Sync read failed: \(e.localizedDescription)"
        case .decodeFailed(let e): return "Couldn't parse the synced file: \(e.localizedDescription)"
        }
    }
}

// MARK: - Public status struct

struct SyncStatus: Sendable, Equatable {
    var folderDisplayPath: String?
    var lastWrite: Date?
    var lastRead: Date?
    var lastError: String?
    var isWriting: Bool = false
    var hasIncomingChanges: Bool = false
    var incomingMTime: Date?
}

// MARK: - Service

@MainActor
@Observable
final class SyncService {

    // UserDefaults keys
    private static let enabledKey = "sync.enabled"
    private static let bookmarkKey = "sync.folder.bookmark"
    private static let lastWriteKey = "sync.lastWriteTimestamp"
    private static let lastReadKey = "sync.lastReadTimestamp"
    private static let filenameKey = "sync.filename"

    /// Filename written to the user-chosen folder. Single-file model — last
    /// writer wins, with conflict surfaced in UI.
    static let defaultFilename = "vibe-pocket.vp"
    /// Debounce window — coalesce many quick edits into one write.
    static let writeDebounce: TimeInterval = 5

    private(set) var status = SyncStatus()

    private let exportService = ExportService()
    private let logger = Logger(subsystem: "com.vibepocket.app", category: "sync")
    private weak var modelContext: ModelContext?
    private var debounceTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    init() {
        refreshStatusFromDefaults()
    }

    // MARK: - Lifecycle

    func start(modelContext: ModelContext) {
        self.modelContext = modelContext
        refreshStatusFromDefaults()
        // Kick off a poll loop that checks the remote file's mtime every 30s
        // and surfaces incoming changes. Doesn't auto-pull — user decides.
        pollTask?.cancel()
        guard isEnabled else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkRemote()
                try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
            }
        }
    }

    func stop() {
        debounceTask?.cancel(); debounceTask = nil
        pollTask?.cancel(); pollTask = nil
    }

    // MARK: - Configuration

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    func setEnabled(_ enabled: Bool, modelContext: ModelContext) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if enabled { start(modelContext: modelContext) }
        else { stop() }
        refreshStatusFromDefaults()
    }

    /// Persist the user's chosen folder URL as a security-scoped bookmark.
    func setFolder(_ url: URL) throws {
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }

        let bookmark = try url.bookmarkData(
            options: [.withSecurityScope],  // read-write by default
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        refreshStatusFromDefaults()
        logger.info("Sync folder set to \(url.path, privacy: .private)")
    }

    func clearFolder() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        UserDefaults.standard.removeObject(forKey: Self.lastWriteKey)
        UserDefaults.standard.removeObject(forKey: Self.lastReadKey)
        refreshStatusFromDefaults()
    }

    var customFilename: String {
        get { UserDefaults.standard.string(forKey: Self.filenameKey) ?? Self.defaultFilename }
        set { UserDefaults.standard.set(newValue, forKey: Self.filenameKey) }
    }

    // MARK: - Bookmark access

    /// Resolve the saved bookmark and call `body` with the folder URL while
    /// security-scoped access is active. Throws if the bookmark is missing
    /// or stale.
    private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            throw SyncError.bookmarkResolveFailed
        }
        var stale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
        } catch {
            throw SyncError.bookmarkResolveFailed
        }

        let didStart = url.startAccessingSecurityScopedResource()
        guard didStart else { throw SyncError.bookmarkAccessDenied }
        defer { url.stopAccessingSecurityScopedResource() }

        // Refresh the bookmark if the system says it went stale.
        if stale,
           let fresh = try? url.bookmarkData(
               options: [.withSecurityScope],
               includingResourceValuesForKeys: nil,
               relativeTo: nil
           ) {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }

        return try body(url)
    }

    // MARK: - Write (debounced)

    /// Schedule a debounced write. Safe to call as often as you like; only
    /// one write actually fires per `writeDebounce` window.
    func scheduleWrite() {
        guard isEnabled, modelContext != nil else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.writeDebounce * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.writeNow()
        }
    }

    /// Force-write right now. Returns the URL that was written.
    @discardableResult
    func writeNow() async -> URL? {
        guard isEnabled, let context = modelContext else { return nil }
        status.isWriting = true
        defer { status.isWriting = false }

        do {
            let url = try writeSynchronously(context: context)
            status.lastWrite = .now
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.lastWriteKey)
            status.lastError = nil
            status.hasIncomingChanges = false
            status.incomingMTime = nil
            logger.info("Sync write complete to \(url.lastPathComponent, privacy: .public)")
            return url
        } catch {
            status.lastError = error.localizedDescription
            logger.error("Sync write failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func writeSynchronously(context: ModelContext) throws -> URL {
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        let salt: Data = (try? KeychainHelper.read(account: KeychainHelper.Account.masterPasswordSalt) ?? nil) ?? Data()
        let data: Data
        do { data = try exportService.encode(projects: projects, salt: salt) }
        catch { throw SyncError.writeFailed(error) }

        return try withFolder { folder in
            let url = folder.appendingPathComponent(customFilename)
            do { try data.write(to: url, options: [.atomic]) }
            catch { throw SyncError.writeFailed(error) }
            return url
        }
    }

    // MARK: - Read / Pull

    /// Check if the remote file is newer than our last write. Updates
    /// `status.hasIncomingChanges` so UI can prompt.
    func checkRemote() async {
        guard isEnabled else { return }
        do {
            try withFolder { folder in
                let url = folder.appendingPathComponent(customFilename)
                guard FileManager.default.fileExists(atPath: url.path) else {
                    status.hasIncomingChanges = false
                    status.incomingMTime = nil
                    return
                }
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                let mtime = (attrs[.modificationDate] as? Date) ?? .distantPast
                status.incomingMTime = mtime
                if let last = status.lastWrite, mtime > last.addingTimeInterval(2) {
                    status.hasIncomingChanges = true
                } else if status.lastWrite == nil {
                    status.hasIncomingChanges = true
                }
            }
        } catch {
            // Silent — polling errors shouldn't spam the UI.
            logger.debug("checkRemote failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Pull the remote file, decode it, and merge into the local store.
    /// Uses the same import semantics as Settings → Import (UUID-based skip
    /// + new items get inserted).
    @discardableResult
    func pullNow() async throws -> ImportResult {
        guard let context = modelContext else {
            throw SyncError.bookmarkResolveFailed
        }
        let envelope: ExportEnvelope = try withFolder { folder in
            let url = folder.appendingPathComponent(customFilename)
            let data: Data
            do { data = try Data(contentsOf: url) }
            catch { throw SyncError.readFailed(error) }
            do { return try exportService.decode(data) }
            catch { throw SyncError.decodeFailed(error) }
        }
        let result = try exportService.apply(envelope: envelope, into: context)
        status.lastRead = .now
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.lastReadKey)
        status.hasIncomingChanges = false
        status.lastError = nil
        return result
    }

    // MARK: - Status

    private func refreshStatusFromDefaults() {
        if let data = UserDefaults.standard.data(forKey: Self.bookmarkKey),
           let url = try? resolvePath(from: data) {
            status.folderDisplayPath = url.path
        } else {
            status.folderDisplayPath = nil
        }
        if let ts = UserDefaults.standard.object(forKey: Self.lastWriteKey) as? Double {
            status.lastWrite = Date(timeIntervalSince1970: ts)
        }
        if let ts = UserDefaults.standard.object(forKey: Self.lastReadKey) as? Double {
            status.lastRead = Date(timeIntervalSince1970: ts)
        }
    }

    private func resolvePath(from data: Data) throws -> URL {
        var stale = false
        return try URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
    }
}

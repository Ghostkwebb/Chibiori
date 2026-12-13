import Foundation
import AppKit
import SwiftData
import Observation

/// Syncs the Chibiori library to iCloud Drive as a JSON file, alongside a local backup mirror
/// and rolling snapshots under `~/Library/Application Support/Chibiori/Backups/`.
///
/// Strategy: Since the app is not sandboxed and runs as the current user,
/// we write directly to ~/Library/Mobile Documents/com~apple~CloudDocs/Chibiori/
/// which is the backing store for iCloud Drive. The macOS `bird` daemon automatically
/// picks up changes there and syncs them — no developer account or special entitlements needed.
///
/// Before replacing an existing backup, we:
/// - Block automatic shrinkage overwrites (e.g., if a local DB was wiped and only 1 title was added).
/// - Rotate the previous valid iCloud file to `Chibiori_CloudSync.previous.json`.
/// - Mirror the latest backup locally and keep up to 5 rolling timestamped snapshots.
///
/// On restore, we check all readable local/iCloud candidates first. If the iCloud file is
/// evicted/offloaded, we trigger `startDownloadingUbiquitousItem` and poll asynchronously
/// until it finishes downloading, then restore and invoke `onRestored`.
@Observable
@MainActor
public final class CloudSyncService: NSObject {
    public static let shared = CloudSyncService()

    // MARK: - Published State

    public var isCloudSyncEnabled: Bool = true
    public var lastCloudSyncDate: Date? = nil
    public var syncStatusText: String = "iCloud Drive Ready"
    public var isSyncing: Bool = false

    // MARK: - Private

    private let fileManager = FileManager.default
    private let syncFileName = "Chibiori_CloudSync.json"
    private let previousSyncFileName = "Chibiori_CloudSync.previous.json"
    private let localMirrorFileName = "Chibiori_LocalBackup.json"
    private let snapshotPrefix = "Chibiori_Snapshot_"
    private let snapshotExtension = "json"
    private let maxSnapshots = 5
    private let snapshotMinIntervalSeconds: TimeInterval = 600 // 10 minutes
    private let folderName = "Chibiori"

    private var restorePollingTask: Task<Void, Never>?
    private let customFolderURL: URL?
    private let customLocalBackupFolderURL: URL?

    public init(folderURL: URL? = nil, localBackupFolderURL: URL? = nil) {
        self.customFolderURL = folderURL
        self.customLocalBackupFolderURL = localBackupFolderURL
        super.init()
        refreshStatusFromDisk()
    }

    // MARK: - Path Resolution

    /// Returns the Chibiori folder inside iCloud Drive root (or an injected folder for tests).
    private var iCloudDriveFolderURL: URL {
        if let customFolderURL {
            return customFolderURL
        }
        let home = fileManager.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    private var syncFileURL: URL {
        iCloudDriveFolderURL.appendingPathComponent(syncFileName)
    }

    private var previousSyncFileURL: URL {
        iCloudDriveFolderURL.appendingPathComponent(previousSyncFileName)
    }

    private var evictedPlaceholderURL: URL {
        iCloudDriveFolderURL.appendingPathComponent(".\(syncFileName).icloud")
    }

    /// Returns the local backup mirror & snapshots directory.
    public var localBackupFolderURL: URL {
        if let customLocalBackupFolderURL {
            return customLocalBackupFolderURL
        }
        if let customFolderURL {
            return customFolderURL.appendingPathComponent("LocalBackups", isDirectory: true)
        }
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    private var localMirrorURL: URL {
        localBackupFolderURL.appendingPathComponent(localMirrorFileName)
    }

    // MARK: - Safety Policy

    /// Blocks automatic backup overwrites when a much smaller library would clobber a larger backup.
    public nonisolated static func shouldBlockShrinkageOverwrite(existingCount: Int, incomingCount: Int) -> Bool {
        existingCount >= 10 && incomingCount < max(3, existingCount / 2)
    }

    // MARK: - Status

    /// Reads the modification date of the existing sync file (if any) to populate status on launch.
    private func refreshStatusFromDisk() {
        let candidates = [syncFileURL, localMirrorURL]
        for url in candidates where fileManager.fileExists(atPath: url.path) {
            if let attrs = try? fileManager.attributesOfItem(atPath: url.path),
               let modDate = attrs[.modificationDate] as? Date {
                self.lastCloudSyncDate = modDate
                self.syncStatusText = url == syncFileURL ? "iCloud Drive Synced" : "Local Backup Ready"
                return
            }
        }
    }

    /// Returns true if iCloud Drive is accessible and writable.
    public var isICloudDriveAvailable: Bool {
        let parent = iCloudDriveFolderURL.deletingLastPathComponent()
        return fileManager.fileExists(atPath: parent.path)
    }

    // MARK: - Backup / Write

    private var backupDebounceTask: Task<Void, Never>?

    /// Schedules an auto cloud backup debounced by 2.5 seconds to avoid repeatedly encoding JSON on every micro-edit.
    public func scheduleAutoCloudBackup(from animes: [TrackedAnime]) {
        guard isCloudSyncEnabled, !animes.isEmpty else { return }
        backupDebounceTask?.cancel()
        backupDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self.performAutoCloudBackup(from: animes, force: false)
        }
    }

    /// Triggers an asynchronous backup only if no cloud sync file or local mirror exists yet on disk.
    public func backupIfNeeded(from animes: [TrackedAnime]) {
        guard isCloudSyncEnabled, !animes.isEmpty else { return }
        guard !fileManager.fileExists(atPath: syncFileURL.path) || !fileManager.fileExists(atPath: localMirrorURL.path) else { return }
        scheduleAutoCloudBackup(from: animes)
    }

    /// Snapshots records synchronously on MainActor, then encodes JSON and writes atomically off the main thread.
    /// Set `force: true` for explicit user-initiated syncs to bypass the shrinkage guard.
    public func performAutoCloudBackup(from animes: [TrackedAnime], force: Bool = false) {
        guard isCloudSyncEnabled, !animes.isEmpty else { return }
        guard !isSyncing else { return }

        isSyncing = true

        // 1. Extract Sendable backup records synchronously on MainActor
        let records = BackupService.shared.makeBackupRecords(from: animes)
        let incomingCount = records.count
        let folderURL = iCloudDriveFolderURL
        let fileURL = syncFileURL
        let previousURL = previousSyncFileURL
        let localFolder = localBackupFolderURL
        let mirrorURL = localMirrorURL
        let snapshotPrefix = self.snapshotPrefix
        let snapshotExtension = self.snapshotExtension
        let maxSnapshots = self.maxSnapshots
        let snapshotMinIntervalSeconds = self.snapshotMinIntervalSeconds

        // 2. Validate against existing backups, rotate previous copy, write iCloud + local mirror + snapshots
        Task.detached(priority: .utility) {
            do {
                let iCloudCount = Self.readableRecordCount(at: fileURL)
                let localCount = Self.readableRecordCount(at: mirrorURL)
                let existingMax = max(iCloudCount, localCount)

                if !force && Self.shouldBlockShrinkageOverwrite(existingCount: existingMax, incomingCount: incomingCount) {
                    await MainActor.run {
                        self.syncStatusText = "Auto-Sync Paused (Backup has \(existingMax) titles vs \(incomingCount) local)"
                        self.isSyncing = false
                    }
                    return
                }

                let data = try BackupService.shared.generateExportData(from: records)
                let fm = FileManager.default

                // Always persist local mirror and rolling snapshots first
                var localWriteSucceeded = false
                do {
                    if !fm.fileExists(atPath: localFolder.path) {
                        try fm.createDirectory(at: localFolder, withIntermediateDirectories: true, attributes: nil)
                    }
                    try data.write(to: mirrorURL, options: .atomic)
                    localWriteSucceeded = true

                    Self.writeRollingSnapshotIfNeeded(
                        data: data,
                        incomingCount: incomingCount,
                        previousLocalCount: localCount,
                        folderURL: localFolder,
                        prefix: snapshotPrefix,
                        ext: snapshotExtension,
                        maxSnapshots: maxSnapshots,
                        minInterval: snapshotMinIntervalSeconds
                    )
                } catch {
                    localWriteSucceeded = false
                }

                // Write to iCloud Drive folder with previous-version rotation
                var iCloudWriteSucceeded = false
                do {
                    if !fm.fileExists(atPath: folderURL.path) {
                        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true, attributes: nil)
                    }

                    if iCloudCount > 0, Self.isFileDownloadedLocally(at: fileURL),
                       let existingData = try? Data(contentsOf: fileURL) {
                        Self.coordinatedWrite(data: existingData, to: previousURL)
                    }

                    iCloudWriteSucceeded = Self.coordinatedWrite(data: data, to: fileURL)
                } catch {
                    iCloudWriteSucceeded = false
                }

                let didWriteLocal = localWriteSucceeded
                let didWriteICloud = iCloudWriteSucceeded

                await MainActor.run {
                    if didWriteICloud {
                        self.lastCloudSyncDate = Date()
                        self.syncStatusText = "iCloud Drive Updated"
                    } else if didWriteLocal {
                        self.lastCloudSyncDate = Date()
                        self.syncStatusText = "Local Backup Saved (iCloud Unavailable)"
                    } else {
                        self.syncStatusText = "Sync Write Failed"
                    }
                    self.isSyncing = false
                }
            } catch {
                await MainActor.run {
                    self.syncStatusText = "Sync Encode Failed"
                    self.isSyncing = false
                }
            }
        }
    }

    // MARK: - Restore on Fresh Mac / Empty DB

    /// Call on app launch. If the local library is empty, restores immediately from the first readable
    /// candidate (`iCloud main` → `iCloud previous` → `local mirror` → `newest local snapshot`).
    /// If none are readable locally and iCloud Drive is available, triggers download and polls asynchronously
    /// until the file arrives, then restores and calls `onRestored`.
    @discardableResult
    public func autoRestoreIfLibraryEmpty(
        context: ModelContext,
        pollIntervalNanoseconds: UInt64 = 1_000_000_000,
        maxPollAttempts: Int = 60,
        onRestored: (@MainActor () -> Void)? = nil
    ) -> Bool {
        let descriptor = FetchDescriptor<TrackedAnime>()
        let count = (try? context.fetchCount(descriptor)) ?? 0
        guard count == 0 else { return false }

        // Try all immediately readable candidates in priority order
        let candidates = restoreCandidateURLs()
        for url in candidates {
            if attemptRestore(from: url, context: context) {
                onRestored?()
                return true
            }
        }

        // If iCloud file is evicted/pending download, trigger download and poll asynchronously
        if isICloudDriveAvailable {
            triggerICloudDownloadIfNeeded()
            startAsyncRestorePolling(
                context: context,
                pollIntervalNanoseconds: pollIntervalNanoseconds,
                maxPollAttempts: maxPollAttempts,
                onRestored: onRestored
            )
            syncStatusText = "Waiting for iCloud Download..."
        }

        return false
    }

    private func restoreCandidateURLs() -> [URL] {
        var candidates: [URL] = [syncFileURL, previousSyncFileURL, localMirrorURL]
        let snapshots = Self.sortedSnapshotURLs(
            in: localBackupFolderURL,
            prefix: snapshotPrefix,
            ext: snapshotExtension
        )
        candidates.append(contentsOf: snapshots)
        return candidates
    }

    private func attemptRestore(from fileURL: URL, context: ModelContext) -> Bool {
        guard fileManager.fileExists(atPath: fileURL.path) else { return false }
        guard Self.isFileDownloadedLocally(at: fileURL) else { return false }
        guard let data = try? Data(contentsOf: fileURL) else { return false }

        do {
            let summary = try BackupService.shared.importBackup(data: data, context: context)
            if summary.insertedCount > 0 {
                let sourceLabel = fileURL == syncFileURL
                    ? "iCloud Drive"
                    : (fileURL == previousSyncFileURL ? "previous iCloud backup" : "local backup")
                syncStatusText = "Restored \(summary.insertedCount) anime from \(sourceLabel)"
                lastCloudSyncDate = Date()
                return true
            }
        } catch {
            // Try next candidate
            return false
        }

        return false
    }

    private func triggerICloudDownloadIfNeeded() {
        let targets = [syncFileURL, evictedPlaceholderURL]
        for url in targets where fileManager.fileExists(atPath: url.path) {
            try? fileManager.startDownloadingUbiquitousItem(at: url)
        }
    }

    private func startAsyncRestorePolling(
        context: ModelContext,
        pollIntervalNanoseconds: UInt64,
        maxPollAttempts: Int,
        onRestored: (@MainActor () -> Void)?
    ) {
        restorePollingTask?.cancel()
        restorePollingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.restorePollingTask = nil }

            for _ in 0..<maxPollAttempts {
                try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
                guard !Task.isCancelled else { return }

                let currentCount = (try? context.fetchCount(FetchDescriptor<TrackedAnime>())) ?? 0
                if currentCount > 0 {
                    return
                }

                if self.attemptRestore(from: self.syncFileURL, context: context) {
                    onRestored?()
                    return
                }
            }

            if self.syncStatusText == "Waiting for iCloud Download..." {
                self.syncStatusText = "iCloud Drive Ready"
            }
        }
    }

    // MARK: - Manual Sync & Utilities

    /// Opens the Chibiori sync folder in Finder so the user can see where the file lives.
    public func revealInFinder() {
        let url = iCloudDriveFolderURL
        if !fileManager.fileExists(atPath: url.path) {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - File Helpers (nonisolated / thread-safe)

    private nonisolated static func isFileDownloadedLocally(at url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        guard let status = values?.ubiquitousItemDownloadingStatus else {
            return true
        }
        return status == .current
    }

    private nonisolated static func readableRecordCount(at url: URL) -> Int {
        guard FileManager.default.fileExists(atPath: url.path),
              isFileDownloadedLocally(at: url),
              let data = try? Data(contentsOf: url),
              let root = try? JSONDecoder().decode(AnimeBackupRoot.self, from: data) else {
            return 0
        }
        return root.records.count
    }

    @discardableResult
    private nonisolated static func coordinatedWrite(data: Data, to fileURL: URL) -> Bool {
        var writeSucceeded = false
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinatorError) { resolvedURL in
            do {
                try data.write(to: resolvedURL, options: .atomic)
                writeSucceeded = true
            } catch {
                writeSucceeded = false
            }
        }
        return writeSucceeded && coordinatorError == nil
    }

    private nonisolated static func sortedSnapshotURLs(in folderURL: URL, prefix: String, ext: String) -> [URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let matching = contents.filter { url in
            url.lastPathComponent.hasPrefix(prefix) && url.pathExtension == ext
        }

        return matching.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if lDate != rDate {
                return lDate > rDate
            }
            return lhs.lastPathComponent > rhs.lastPathComponent
        }
    }

    private nonisolated static func writeRollingSnapshotIfNeeded(
        data: Data,
        incomingCount: Int,
        previousLocalCount: Int,
        folderURL: URL,
        prefix: String,
        ext: String,
        maxSnapshots: Int,
        minInterval: TimeInterval
    ) {
        let existing = sortedSnapshotURLs(in: folderURL, prefix: prefix, ext: ext)
        var shouldWrite = existing.isEmpty || incomingCount != previousLocalCount

        if !shouldWrite, let newest = existing.first,
           let modDate = try? newest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
            shouldWrite = Date().timeIntervalSince(modDate) >= minInterval
        }

        guard shouldWrite else { return }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"

        var snapshotURL = folderURL.appendingPathComponent("\(prefix)\(formatter.string(from: Date())).\(ext)")
        if FileManager.default.fileExists(atPath: snapshotURL.path) {
            let suffix = UUID().uuidString.prefix(6)
            snapshotURL = folderURL.appendingPathComponent("\(prefix)\(formatter.string(from: Date()))_\(suffix).\(ext)")
        }

        try? data.write(to: snapshotURL, options: .atomic)

        let updated = sortedSnapshotURLs(in: folderURL, prefix: prefix, ext: ext)
        if updated.count > maxSnapshots {
            for oldURL in updated.dropFirst(maxSnapshots) {
                try? FileManager.default.removeItem(at: oldURL)
            }
        }
    }
}

import Foundation
import SQLite3

public enum StoreLocationManager {
    public static let dedicatedFolderName = "Chibiori"
    public static let dedicatedStoreFileName = "Chibiori.store"
    public static let legacyStoreFileName = "default.store"

    /// Returns `<Application Support>/Chibiori/Chibiori.store`.
    public static func defaultDedicatedStoreURL(appSupportURL: URL? = nil) -> URL {
        let base = appSupportURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base
            .appendingPathComponent(dedicatedFolderName, isDirectory: true)
            .appendingPathComponent(dedicatedStoreFileName)
    }

    /// Returns `<Application Support>/default.store`.
    public static func defaultLegacyStoreURL(appSupportURL: URL? = nil) -> URL {
        let base = appSupportURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(legacyStoreFileName)
    }

    /// Ensures the dedicated store directory exists, runs a safe one-time migration from `default.store` if needed,
    /// and returns the dedicated store URL.
    public static func prepareDedicatedStoreURL(
        appSupportURL: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let targetURL = defaultDedicatedStoreURL(appSupportURL: appSupportURL)
        let legacyURL = defaultLegacyStoreURL(appSupportURL: appSupportURL)
        migrateLegacyStoreIfNeeded(from: legacyURL, to: targetURL, fileManager: fileManager)
        return targetURL
    }

    /// Copies a non-empty, Chibiori-schema legacy `default.store` (folding any WAL frames via SQLite checkpoint)
    /// into the dedicated `Chibiori.store` path without modifying or deleting `default.store`.
    @discardableResult
    public static func migrateLegacyStoreIfNeeded(
        from legacyURL: URL,
        to targetURL: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        let targetDir = targetURL.deletingLastPathComponent()
        try? fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)

        // Never overwrite an existing dedicated store.
        if fileManager.fileExists(atPath: targetURL.path) {
            return false
        }

        // Nothing to migrate if legacy store does not exist.
        guard fileManager.fileExists(atPath: legacyURL.path) else {
            return false
        }

        let stagingDir = fileManager.temporaryDirectory
            .appendingPathComponent("Chibiori_StoreMigration_\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        do {
            try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let stagedStoreURL = stagingDir.appendingPathComponent("legacy.store")
            try fileManager.copyItem(at: legacyURL, to: stagedStoreURL)

            for suffix in ["-wal", "-shm"] {
                let sidecarSource = URL(fileURLWithPath: legacyURL.path + suffix)
                if fileManager.fileExists(atPath: sidecarSource.path) {
                    let sidecarDest = URL(fileURLWithPath: stagedStoreURL.path + suffix)
                    try fileManager.copyItem(at: sidecarSource, to: sidecarDest)
                }
            }

            guard checkpointAndValidateTrackedAnimeCount(at: stagedStoreURL) > 0 else {
                return false
            }

            try fileManager.moveItem(at: stagedStoreURL, to: targetURL)
            return true
        } catch {
            return false
        }
    }

    private static func checkpointAndValidateTrackedAnimeCount(at storeURL: URL) -> Int {
        var db: OpaquePointer?
        guard sqlite3_open_v2(storeURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return 0
        }
        defer {
            sqlite3_close(db)
        }

        // Fold any copied WAL frames into the main database file so moving the single .store file is complete.
        sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)

        var tableStmt: OpaquePointer?
        let tableSQL = "SELECT name FROM sqlite_master WHERE type='table' AND name='ZTRACKEDANIME';"
        guard sqlite3_prepare_v2(db, tableSQL, -1, &tableStmt, nil) == SQLITE_OK else {
            return 0
        }
        let hasTrackedAnimeTable = (sqlite3_step(tableStmt) == SQLITE_ROW)
        sqlite3_finalize(tableStmt)

        guard hasTrackedAnimeTable else {
            return 0
        }

        var countStmt: OpaquePointer?
        let countSQL = "SELECT COUNT(*) FROM ZTRACKEDANIME;"
        guard sqlite3_prepare_v2(db, countSQL, -1, &countStmt, nil) == SQLITE_OK else {
            return 0
        }
        let rowCount: Int
        if sqlite3_step(countStmt) == SQLITE_ROW {
            rowCount = Int(sqlite3_column_int64(countStmt, 0))
        } else {
            rowCount = 0
        }
        sqlite3_finalize(countStmt)

        return rowCount
    }
}

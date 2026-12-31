import Collaboration
import Foundation
import SQLite3

/// One row of Apple's TCC privacy database.
struct TCCRecord {
    let service: String
    let client: String
    let authValue: Int32
    let lastModified: Int64
}

/// Read-only access to Apple's TCC databases, which record every app's
/// privacy permissions. Reading them requires Full Disk Access.
enum TCCDatabase {
    /// System-wide permissions (Full Disk Access, Accessibility, Screen Recording…).
    static let systemPath = "/Library/Application Support/com.apple.TCC/TCC.db"
    /// User-granted permissions (Camera, Microphone, Contacts…).
    static let userPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
        .path
    /// Location permissions, kept by locationd.
    static let locationPath = "/var/db/locationd/clients.plist"

    /// Reading the system TCC database is the definitive Full Disk Access test.
    static var hasFullDiskAccess: Bool {
        FileManager.default.isReadableFile(atPath: systemPath)
    }

    /// False on macOS 27+, which no longer keeps a per-user TCC.db: Camera,
    /// Microphone, Contacts… can't be read there. (Without Full Disk Access
    /// this is also false, but then no data is shown at all.)
    static var hasUserDatabase: Bool {
        FileManager.default.fileExists(atPath: userPath)
    }

    /// Newest modification date across both TCC databases — the cheap
    /// (one `stat` each) change signal used for live monitoring.
    static var modificationDate: Date? {
        [systemPath, userPath].compactMap(modificationDate(of:)).max()
    }

    /// Kept apart: locationd rewrites its file often, even when nothing changed.
    static var locationModificationDate: Date? {
        modificationDate(of: locationPath)
    }

    private static func modificationDate(of path: String) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }

    /// Reads both databases and merges their rows. A database we have no access
    /// to contributes no records; nil means one that should be readable wasn't,
    /// which must not look like "no app has any permission".
    static func fetchRecords() -> [TCCRecord]? {
        var records: [TCCRecord] = []
        for path in [systemPath, userPath] where FileManager.default.isReadableFile(atPath: path) {
            guard let rows = readDatabase(at: path) else { return nil }
            records.append(contentsOf: rows)
        }
        return records
    }

    /// Location permissions live in locationd's registry, not TCC. That file is
    /// world-readable (no Full Disk Access needed) and records, per client:
    ///   `Authorized == true`  → granted
    ///   `Authorized == false` → denied
    ///   no `Authorized` key   → registered with locationd, never decided
    /// Entries marked `SuppressShowingInSettings` are hidden from System
    /// Settings, so they're skipped here too. So are other users' choices: keys
    /// start with the ID of the account they belong to. Nil if the file can't be read.
    static func locationClientAuthorization(at path: String = locationPath,
                                            user: UUID? = currentUser) -> [String: PermissionStatus]? {
        guard let plist = NSDictionary(contentsOfFile: path) as? [String: Any] else { return nil }

        var result: [String: PermissionStatus] = [:]
        for (key, value) in plist {
            guard let entry = value as? [String: Any] else { continue }
            if let user, let owner = UUID(uuidString: String(key.prefix(36))), owner != user { continue }
            guard entry["SuppressShowingInSettings"] as? Bool != true else { continue }
            guard let bundleID = locationBundleID(key: key, entry: entry) else { continue }

            switch entry["Authorized"] as? Bool {
            case .some(true): result[bundleID] = .authorized
            case .some(false): result[bundleID] = .denied
            case .none: result[bundleID] = .notRequested
            }
        }
        return result
    }

    /// The account's ID, the same one locationd puts in front of its keys.
    private static let currentUser = CBUserIdentity(posixUID: getuid(), authority: .default())?.uniqueIdentifier

    /// Registry keys look like `<UUID>:<bundle-id>:`, and entries usually carry
    /// an explicit `BundleId` field — prefer that, fall back to the key suffix.
    private static func locationBundleID(key: String, entry: [String: Any]) -> String? {
        if let bundleID = entry["BundleId"] as? String, !bundleID.isEmpty {
            return bundleID
        }
        let parts = key.split(separator: ":")
        guard parts.count >= 2 else { return nil }
        let bundleID = String(parts[1])
        return bundleID.isEmpty ? nil : bundleID
    }

    /// TCC stores `last_modified` as epoch seconds. Different macOS versions
    /// have used Unix epoch (1970) and Apple epoch (2001) — auto-detect:
    /// values ≥ 1e9 can only be Unix; smaller ones are Apple epoch.
    /// Returns nil for unset rows or implausible dates (clock skew).
    static func date(fromLastModified seconds: Int64) -> Date? {
        guard seconds > 0 else { return nil }
        let date = seconds >= 1_000_000_000
            ? Date(timeIntervalSince1970: TimeInterval(seconds))
            : Date(timeIntervalSinceReferenceDate: TimeInterval(seconds))
        return date < Date() && date > Date(timeIntervalSinceReferenceDate: 0) ? date : nil
    }

    /// Nil if it can't be read to the end: locked, damaged, or a new format.
    static func readDatabase(at path: String) -> [TCCRecord]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1_000) // macOS may be writing to it

        let sql = "SELECT service, client, auth_value, last_modified FROM access"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var records: [TCCRecord] = []
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            let service = stringColumn(statement, 0) ?? ""
            let client = stringColumn(statement, 1) ?? ""
            let authValue = sqlite3_column_int(statement, 2)
            let lastModified = Int64(sqlite3_column_int64(statement, 3))
            records.append(TCCRecord(service: service, client: client, authValue: authValue, lastModified: lastModified))
            result = sqlite3_step(statement)
        }
        return result == SQLITE_DONE ? records : nil
    }

    private static func stringColumn(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: cString)
    }
}

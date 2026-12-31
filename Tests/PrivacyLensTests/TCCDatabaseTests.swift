import SQLite3
import XCTest
@testable import PrivacyLens

/// A failed read must be nil: an empty list would say that no app has any permission.
final class TCCDatabaseReadTests: XCTestCase {
    private let path = FileManager.default.temporaryDirectory
        .appendingPathComponent("PrivacyLensTests-\(UUID().uuidString).db").path
    private var db: OpaquePointer?

    override func setUp() { XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK) }

    override func tearDown() {
        sqlite3_close(db)
        try? FileManager.default.removeItem(atPath: path)
    }

    private func run(_ sql: String) { XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK) }

    private func createTable() {
        run("CREATE TABLE access (service TEXT, client TEXT, auth_value INTEGER, last_modified INTEGER)")
    }

    func testReadsRows() {
        createTable()
        XCTAssertEqual(TCCDatabase.readDatabase(at: path)?.count, 0) // empty, but read
        run("INSERT INTO access VALUES ('kTCCServiceCamera', 'com.example.Foo', 2, 5)")
        XCTAssertEqual(TCCDatabase.readDatabase(at: path)?.map(\.client), ["com.example.Foo"])
    }

    func testLockedDatabaseIsAFailure() {
        createTable()
        run("BEGIN EXCLUSIVE")
        XCTAssertNil(TCCDatabase.readDatabase(at: path))
        run("COMMIT")
        XCTAssertNotNil(TCCDatabase.readDatabase(at: path))
    }

    func testChangedFormatIsAFailure() {
        run("CREATE TABLE access (service TEXT, client TEXT, allowed INTEGER)")
        XCTAssertNil(TCCDatabase.readDatabase(at: path))
    }

    func testDamagedFileIsAFailure() throws {
        sqlite3_close(db); db = nil
        try Data(repeating: 7, count: 4096).write(to: URL(fileURLWithPath: path))
        XCTAssertNil(TCCDatabase.readDatabase(at: path))
    }

    func testOtherUsersLocationChoicesAreIgnored() throws {
        let me = UUID(), other = UUID()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("PrivacyLensTests-\(UUID()).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        try ([
            "\(me):icom.example.Foo:": ["BundleId": "com.example.Foo", "Authorized": true],
            "\(other):icom.example.Foo:": ["BundleId": "com.example.Foo", "Authorized": false],
            "\(other):icom.example.Bar:": ["BundleId": "com.example.Bar", "Authorized": true],
            "com.example.Shared": ["BundleId": "com.example.Shared", "Authorized": true],
        ] as NSDictionary).write(to: file)
        XCTAssertEqual(TCCDatabase.locationClientAuthorization(at: file.path, user: me),
                       ["com.example.Foo": .authorized, "com.example.Shared": .authorized])
    }
}

/// The epoch auto-detection heuristic: values ≥ 1e9 are Unix epoch,
/// smaller ones Apple epoch (2001-01-01).
final class TCCDatabaseDateTests: XCTestCase {
    func testZeroAndNegativeReturnNil() {
        XCTAssertNil(TCCDatabase.date(fromLastModified: 0))
        XCTAssertNil(TCCDatabase.date(fromLastModified: -5))
    }

    func testUnixEpoch() {
        let date = TCCDatabase.date(fromLastModified: 1_700_000_000)
        XCTAssertEqual(date?.timeIntervalSince1970 ?? 0, 1_700_000_000, accuracy: 1)
    }

    func testAppleEpoch() {
        // Apple-epoch seconds since 2001-01-01 (well below 1e9).
        let seconds: Int64 = 500_000_000
        let date = TCCDatabase.date(fromLastModified: seconds)
        XCTAssertEqual(date?.timeIntervalSinceReferenceDate ?? 0, TimeInterval(seconds), accuracy: 1)
    }

    func testFutureDateRejected() {
        XCTAssertNil(TCCDatabase.date(fromLastModified: 4_000_000_000)) // year 2096
    }
}

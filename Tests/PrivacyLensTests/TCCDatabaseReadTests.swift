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
}

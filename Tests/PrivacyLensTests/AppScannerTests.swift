import XCTest
@testable import PrivacyLens

final class AppScannerTests: XCTestCase {
    /// Safari's entry in Applications is marked hidden, and every Mac has Safari.
    func testScannerFindsSafari() {
        XCTAssertTrue(AppScanner.scanInstalledApps().contains { $0.bundleID == "com.apple.Safari" })
    }

    /// The signal for a new scan must cover the apps the scan finds.
    func testAppPathsIncludeSafari() throws {
        let safari = try XCTUnwrap(AppScanner.scanInstalledApps().first { $0.bundleID == "com.apple.Safari" })
        XCTAssertTrue(AppScanner.appPaths.contains(safari.path.path))
    }

    /// iPhone and iPad apps have no Contents folder, only a link to the app inside.
    func testFindsInfoPlistOfiPhoneApps() throws {
        let files = FileManager.default
        let app = files.temporaryDirectory.appendingPathComponent("PrivacyLensTests-\(UUID()).app")
        defer { try? files.removeItem(at: app) }
        let inner = app.appendingPathComponent("Wrapper/Foo.app")
        try files.createDirectory(at: inner, withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: app.path + "/WrappedBundle", withDestinationPath: "Wrapper/Foo.app")
        XCTAssertFalse(AppScanner.hasInfoPlist(app.path)) // still being copied
        try Data().write(to: inner.appendingPathComponent("Info.plist"))
        XCTAssertTrue(AppScanner.hasInfoPlist(app.path))
    }
}

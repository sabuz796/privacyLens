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
}

import XCTest
@testable import PrivacyLens

final class PermissionResolverTests: XCTestCase {
    private let app = InstalledApp(
        bundleID: "com.example.Foo",
        name: "Foo",
        path: URL(fileURLWithPath: "/Applications/Foo.app")
    )

    private func record(service: String, client: String, auth: Int32) -> TCCRecord {
        TCCRecord(service: service, client: client, authValue: auth, lastModified: 0)
    }

    // MARK: auth_value mapping

    func testAuthValueMapping() {
        XCTAssertEqual(PermissionResolver.status(forAuthValue: 2), .authorized)
        XCTAssertEqual(PermissionResolver.status(forAuthValue: 0), .denied)
        XCTAssertEqual(PermissionResolver.status(forAuthValue: 1), .unknown) // legacy one-shot
        XCTAssertEqual(PermissionResolver.status(forAuthValue: 3), .limited) // some photos
    }

    // MARK: client matching

    func testMatchesBundleIDClient() {
        XCTAssertTrue(PermissionResolver.isClient("com.example.Foo", of: app, folder: "/Applications/Foo.app/"))
    }

    func testMatchesExecutablePathClient() {
        XCTAssertTrue(PermissionResolver.isClient(
            "/Applications/Foo.app/Contents/MacOS/Foo", of: app, folder: "/Applications/Foo.app/"))
    }

    func testRejectsForeignPath() {
        XCTAssertFalse(PermissionResolver.isClient(
            "/Applications/Bar.app/Contents/MacOS/Bar", of: app, folder: "/Applications/Foo.app/"))
    }

    func testRejectsLookalikePathPrefix() {
        XCTAssertFalse(PermissionResolver.isClient(
            "/Applications/Foo.app.bak/Contents/MacOS/x", of: app, folder: "/Applications/Foo.app/"))
    }

    func testRejectsOtherBundleID() {
        XCTAssertFalse(PermissionResolver.isClient("com.example.Bar", of: app, folder: "/Applications/Foo.app/"))
    }

    // MARK: resolve

    func testResolveGrantedAndDenied() {
        let records = [
            record(service: "kTCCServiceCamera", client: "com.example.Foo", auth: 2),
            record(service: "kTCCServiceMicrophone", client: "com.example.Foo", auth: 0),
        ]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.camera], .authorized)
        XCTAssertEqual(resolved.statuses[.microphone], .denied)
        XCTAssertEqual(resolved.statuses[.location], .notRequested)
    }

    func testResolvePathBasedClient() {
        let records = [
            record(service: "kTCCServiceSystemPolicyAllFiles",
                   client: "/Applications/Foo.app/Contents/MacOS/Foo", auth: 2),
        ]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.fullDiskAccess], .authorized)
    }

    func testResolveAnyGrantedRowWins() {
        let records = [
            record(service: "kTCCServiceCamera", client: "com.example.Foo", auth: 0),
            record(service: "kTCCServiceCamera", client: "com.example.Foo", auth: 2),
        ]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.camera], .authorized)
    }

    func testDateBelongsToTheShownStatus() {
        let service = "kTCCServiceCamera", allowed: Int64 = 1_600_000_000, denied: Int64 = 1_700_000_000
        let records = [
            TCCRecord(service: service, client: "com.example.Foo", authValue: 2, lastModified: allowed),
            TCCRecord(service: service, client: "/Applications/Foo.app/Contents/MacOS/Foo", authValue: 0, lastModified: denied),
        ]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.camera], .authorized)
        XCTAssertEqual(resolved.timestamps[.camera], Date(timeIntervalSince1970: TimeInterval(allowed)))
    }

    func testResolveAllDeniedWins() {
        let records = [
            record(service: "kTCCServiceCamera", client: "com.example.Foo", auth: 0),
            record(service: "kTCCServiceCamera", client: "com.example.Foo", auth: 0),
        ]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.camera], .denied)
    }

    func testResolveLocationFallback() {
        let resolved = PermissionResolver.resolve(
            for: app, records: [], locationClients: ["com.example.Foo": .authorized])
        XCTAssertEqual(resolved.statuses[.location], .authorized)
    }

    func testUnreadableLocationListIsNotNotRequested() {
        let resolved = PermissionResolver.resolve(for: app, records: [], locationClients: nil)
        XCTAssertEqual(resolved.statuses[.location], .unavailable)
        XCTAssertNil(TCCDatabase.locationClientAuthorization(at: "/nonexistent.plist"))
    }

    func testLimitedPhotosAccess() {
        let records = [record(service: "kTCCServicePhotos", client: "com.example.Foo", auth: 3)]
        let resolved = PermissionResolver.resolve(for: app, records: records, locationClients: [:])
        XCTAssertEqual(resolved.statuses[.photos], .limited)
        XCTAssertEqual(AppEntry(app: app, permissions: resolved).grantedCount, 1)
        XCTAssertTrue(PermissionStatus.limited.isGranted) // the Photos filter and row icons include it
        XCTAssertFalse(PermissionStatus.unavailable.isGranted)
    }

    /// Safari's entry in Applications is marked hidden, and every Mac has Safari.
    func testScannerFindsSafari() {
        XCTAssertTrue(AppScanner.scanInstalledApps().contains { $0.bundleID == "com.apple.Safari" })
    }

    func testResolveUntouchedServicesAreNotRequested() {
        let resolved = PermissionResolver.resolve(for: app, records: [], locationClients: [:])
        XCTAssertEqual(resolved.statuses.count, PermissionService.allCases.count)
        XCTAssertTrue(resolved.statuses.values.allSatisfy { $0 == .notRequested })
    }

    func testMissingUserDatabaseMarksUserScopedUnavailable() {
        let records = [record(service: "kTCCServiceAccessibility", client: "com.example.Foo", auth: 2)]
        let resolved = PermissionResolver.resolve(
            for: app, records: records, locationClients: [:], userDatabaseAvailable: false)
        XCTAssertEqual(resolved.statuses[.camera], .unavailable)
        XCTAssertEqual(resolved.statuses[.microphone], .unavailable)
        XCTAssertEqual(resolved.statuses[.accessibility], .authorized)   // system DB still read
        XCTAssertEqual(resolved.statuses[.screenRecording], .notRequested) // system DB, no row
        XCTAssertEqual(resolved.statuses[.location], .notRequested)       // locationd, not TCC
    }

    // MARK: TCC names and app folders

    /// macOS's own names, as listed in tccd. A wrong one silently shows "Not Requested".
    func testServiceKeysAreMacOSNames() {
        let expected: [PermissionService: String] = [
            .fullDiskAccess: "kTCCServiceSystemPolicyAllFiles", .camera: "kTCCServiceCamera",
            .microphone: "kTCCServiceMicrophone", .screenRecording: "kTCCServiceScreenCapture",
            .accessibility: "kTCCServiceAccessibility", .location: "kTCCServiceLocation",
            .contacts: "kTCCServiceAddressBook", .calendar: "kTCCServiceCalendar",
            .reminders: "kTCCServiceReminders", .photos: "kTCCServicePhotos",
            .desktopFolder: "kTCCServiceSystemPolicyDesktopFolder",
            .documentsFolder: "kTCCServiceSystemPolicyDocumentsFolder",
            .downloadsFolder: "kTCCServiceSystemPolicyDownloadsFolder",
            .networkVolumes: "kTCCServiceSystemPolicyNetworkVolumes",
            .removableVolumes: "kTCCServiceSystemPolicyRemovableVolumes",
        ]
        for service in PermissionService.allCases {
            XCTAssertEqual(service.tccServiceKey, expected[service])
        }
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

    /// The signal for a new scan must cover the apps the scan finds.
    func testAppPathsIncludeSafari() throws {
        let safari = try XCTUnwrap(AppScanner.scanInstalledApps().first { $0.bundleID == "com.apple.Safari" })
        XCTAssertTrue(AppScanner.appPaths.contains(safari.path.path))
    }

    // MARK: risk level

    func testRiskCombos() {
        func entry(_ statuses: [PermissionService: PermissionStatus]) -> AppEntry {
            var permissions = ResolvedPermissions()
            permissions.statuses = statuses
            return AppEntry(app: app, permissions: permissions)
        }
        XCTAssertEqual(entry([.accessibility: .authorized, .screenRecording: .authorized]).riskLevel, .high)
        XCTAssertEqual(entry([.accessibility: .authorized]).riskLevel, .elevated)
        XCTAssertEqual(entry([.fullDiskAccess: .authorized]).riskLevel, .elevated)
        XCTAssertEqual(entry([.camera: .authorized]).riskLevel, .none)
        XCTAssertEqual(entry([:]).riskLevel, .none)
    }
}
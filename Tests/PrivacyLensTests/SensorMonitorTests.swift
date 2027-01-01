import XCTest
@testable import PrivacyLens

final class SensorMonitorTests: XCTestCase {
    func testHelperProcessMapsToParentApp() {
        let parent = { SensorMonitor.parentBundleID($0, isInstalled: { _ in true }) }
        XCTAssertEqual(parent("com.google.Chrome.helper"), "com.google.Chrome")
        XCTAssertEqual(parent("com.tinyspeck.slackmacgap.helper.Renderer"), "com.tinyspeck.slackmacgap")
        XCTAssertEqual(parent("us.zoom.xos"), "us.zoom.xos")
        XCTAssertEqual(parent("com.helper"), "com.helper") // too short to strip
        // "Helper" is part of the app's own ID: there is no com.example app.
        XCTAssertEqual(SensorMonitor.parentBundleID("com.example.MeetingHelper", isInstalled: { _ in false }),
                       "com.example.MeetingHelper")
    }

    func testOnlyTheMediaControlsAreNotMicrophoneUse() {
        let isUse = SensorMonitor.isMicrophoneUse(executable:)
        XCTAssertFalse(isUse("/System/Library/CoreServices/MediaRemoteUIService.app/Contents/MacOS/MediaRemoteUIService"))
        // An app that copies their name or ID still shows.
        XCTAssertTrue(isUse("/Applications/MediaRemoteUIService.app/Contents/MacOS/MediaRemoteUIService"))
        XCTAssertTrue(isUse("/System/Applications/VoiceMemos.app/Contents/MacOS/VoiceMemos")) // so do other Apple apps
        XCTAssertTrue(isUse(nil))                                                             // and unknown ones
    }

    func testExecutablePath() {
        XCTAssertEqual(SensorMonitor.executablePath(1), "/sbin/launchd")
        XCTAssertNil(SensorMonitor.executablePath(-1))
    }
}

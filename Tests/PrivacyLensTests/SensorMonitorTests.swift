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
        XCTAssertFalse(SensorMonitor.isMicrophoneUse("com.apple.MediaRemoteUIService"))
        XCTAssertTrue(SensorMonitor.isMicrophoneUse("com.apple.VoiceMemos")) // other Apple apps still show
        XCTAssertTrue(SensorMonitor.isMicrophoneUse("us.zoom.xos"))
        XCTAssertTrue(SensorMonitor.isMicrophoneUse(nil))                    // so do unknown ones
    }
}

import XCTest
@testable import PrivacyLens

final class SensorHistoryTests: XCTestCase {
    private let zoomMic = SensorUse(sensor: .microphone, bundleID: "us.zoom.xos")
    private let unknownCamera = SensorUse(sensor: .camera, bundleID: nil)
    private let t0 = Date(timeIntervalSince1970: 1_000)

    func testStartAndStop() {
        var history = SensorHistory()
        XCTAssertTrue(history.update(current: [zoomMic], now: t0))
        XCTAssertEqual(history.active.map(\.use), [zoomMic])
        XCTAssertTrue(history.recent.isEmpty)

        XCTAssertFalse(history.update(current: [zoomMic], now: t0 + 2)) // unchanged
        XCTAssertTrue(history.update(current: [], now: t0 + 60))
        XCTAssertTrue(history.active.isEmpty)
        XCTAssertEqual(history.recent.first?.start, t0)
        XCTAssertEqual(history.recent.first?.end, t0 + 60)
    }

    func testReuseStartsNewEvent() {
        var history = SensorHistory()
        history.update(current: [zoomMic], now: t0)
        history.update(current: [], now: t0 + 10)
        history.update(current: [zoomMic, unknownCamera], now: t0 + 20)
        XCTAssertEqual(history.events.count, 3)
        XCTAssertEqual(Set(history.active.map(\.use)), [zoomMic, unknownCamera])
    }

    func testTrimKeepsActiveEvents() {
        var history = SensorHistory()
        history.update(current: [unknownCamera], now: t0) // stays active throughout
        for i in 0..<(SensorHistory.limit + 10) {
            let use = SensorUse(sensor: .microphone, bundleID: "app\(i)")
            history.update(current: [unknownCamera, use], now: t0 + Double(i * 2 + 1))
            history.update(current: [unknownCamera], now: t0 + Double(i * 2 + 2))
        }
        XCTAssertEqual(history.events.count, SensorHistory.limit)
        XCTAssertEqual(history.active.map(\.use), [unknownCamera])
        XCTAssertEqual(history.recent.first?.use.bundleID, "app\(SensorHistory.limit + 9)") // newest kept
    }

    func testTrimKeepsEachAppsLatestUse() {
        let safariCamera = SensorUse(sensor: .camera, bundleID: "com.apple.Safari")
        var history = SensorHistory()
        history.update(current: [safariCamera], now: t0)
        for i in 1...(SensorHistory.limit + 10) {            // then another app, many times
            history.update(current: [zoomMic], now: t0 + Double(i * 4))
            history.update(current: [], now: t0 + Double(i * 4 + 2))
        }
        XCTAssertEqual(history.events.count, SensorHistory.limit)
        XCTAssertNotNil(history.lastUse(of: .camera, by: "com.apple.Safari"))
    }

    func testUseEndsAtTheLastCheckBeforeSleep() {
        var history = SensorHistory()
        history.update(current: [zoomMic, unknownCamera], now: t0)
        XCTAssertFalse(history.update(current: [zoomMic, unknownCamera], now: t0 + 2, lastCheck: t0))
        // Nine hours later the microphone is off and the camera is on.
        XCTAssertTrue(history.update(current: [unknownCamera], now: t0 + 32_400, lastCheck: t0 + 2))
        XCTAssertEqual(history.lastUse(of: .microphone, by: "us.zoom.xos")?.end, t0 + 2)
        XCTAssertEqual(history.active.map(\.start), [t0 + 32_400])
    }

    func testClearRecentKeepsActive() {
        var history = SensorHistory()
        history.update(current: [zoomMic], now: t0)
        history.update(current: [unknownCamera], now: t0 + 5)
        history.clearRecent()
        XCTAssertEqual(history.events.map(\.use), [unknownCamera])
    }

    func testRecentListsEachAppOnceAndSkipsActive() {
        var history = SensorHistory()
        history.update(current: [zoomMic], now: t0)
        history.update(current: [], now: t0 + 10)
        history.update(current: [zoomMic], now: t0 + 20)
        history.update(current: [], now: t0 + 30)
        XCTAssertEqual(history.recent.count, 1)                 // two sessions, one row
        XCTAssertEqual(history.recent.first?.end, t0 + 30)      // the newest one
        history.update(current: [zoomMic], now: t0 + 40)
        XCTAssertTrue(history.recent.isEmpty)                   // shown under In Use Now instead
    }

    func testLastUseFindsNewestEventForAppAndSensor() {
        var history = SensorHistory()
        history.update(current: [zoomMic], now: t0)
        history.update(current: [], now: t0 + 10)
        history.update(current: [zoomMic], now: t0 + 20) // newer, still going
        XCTAssertEqual(history.lastUse(of: .microphone, by: "us.zoom.xos")?.start, t0 + 20)
        XCTAssertNil(history.lastUse(of: .microphone, by: "us.zoom.xos")?.end)
        XCTAssertNil(history.lastUse(of: .camera, by: "us.zoom.xos"))
        XCTAssertNil(history.lastUse(of: .microphone, by: "other.app"))
    }

    func testCameraIsUnknownOnlyAfterTwoUnnamedChecks() {
        let photoBooth: Set<String?> = ["com.apple.PhotoBooth"]
        let named: Set<SensorUse> = [SensorUse(sensor: .camera, bundleID: "com.apple.PhotoBooth")]
        var check = CameraCheck()
        XCTAssertEqual(check.uses(cameraOn: true, apps: []), [])          // on, not named yet
        XCTAssertEqual(check.uses(cameraOn: true, apps: photoBooth), named)
        XCTAssertEqual(check.uses(cameraOn: true, apps: []), [])          // app stopped, camera still turning off
        XCTAssertEqual(check.uses(cameraOn: false, apps: []), [])
        XCTAssertEqual(check.uses(cameraOn: true, apps: []), [])
        XCTAssertEqual(check.uses(cameraOn: true, apps: []), [unknownCamera]) // really unknown
        XCTAssertEqual(check.uses(cameraOn: true, apps: []), [unknownCamera]) // and stays listed
        // A process that belongs to no app, next to a named one: both are shown.
        XCTAssertEqual(check.uses(cameraOn: true, apps: ["com.apple.PhotoBooth", nil]), named.union([unknownCamera]))
    }

    func testOpenEventsFromLastLaunchEndWhenLastSeen() {
        var history = SensorHistory()
        history.update(current: [zoomMic], now: t0)
        var unseen = history
        history.closeOpenEvents(lastSeen: t0 + 30)
        history.update(current: [], now: t0 + 9_999)            // relaunched much later
        XCTAssertEqual(history.recent.first?.end, t0 + 30)
        unseen.closeOpenEvents(lastSeen: nil)
        XCTAssertEqual(unseen.recent.first?.end, t0)            // never before it started
    }

    func testExpiryDropsOnlyOldFinishedUses() {
        let day: TimeInterval = 86_400
        let safari = SensorUse(sensor: .microphone, bundleID: "com.apple.Safari")
        var history = SensorHistory()
        history.update(current: [zoomMic, unknownCamera], now: t0) // camera stays on throughout
        history.update(current: [unknownCamera], now: t0 + 10)
        history.update(current: [unknownCamera, safari], now: t0 + 6 * day)
        history.update(current: [unknownCamera], now: t0 + 6 * day + 10)

        XCTAssertFalse(history.removeExpired(days: 0, now: t0 + 999 * day)) // until cleared
        XCTAssertFalse(history.removeExpired(days: 7, now: t0 + 7 * day))   // 10 s short of a week
        XCTAssertTrue(history.removeExpired(days: 7, now: t0 + 7 * day + 11))
        XCTAssertEqual(Set(history.events.map(\.use)), [unknownCamera, safari])
        XCTAssertEqual(history.active.map(\.use), [unknownCamera])
    }

    func testStartedListsEachNewAppOnce() {
        let zoomCamera = SensorUse(sensor: .camera, bundleID: "us.zoom.xos")
        var old = SensorHistory()
        old.update(current: [unknownCamera], now: t0)
        var new = old
        new.update(current: [unknownCamera, zoomMic, zoomCamera], now: t0 + 2)
        XCTAssertEqual(new.started(since: old).map(\.bundleID), ["us.zoom.xos"])
        XCTAssertTrue(new.started(since: new).isEmpty) // still going: no second message
        var stopped = new
        stopped.update(current: [], now: t0 + 4)
        XCTAssertTrue(stopped.started(since: new).isEmpty) // stopping is silent
    }

    func testNotificationMessage() {
        XCTAssertEqual(SensorNotifier.message(app: "Safari", sensors: [.camera]), "Safari is using your camera")
        XCTAssertEqual(SensorNotifier.message(app: "Zoom", sensors: [.microphone]), "Zoom is using your microphone")
        XCTAssertEqual(SensorNotifier.message(app: "FaceTime", sensors: [.microphone, .camera]),
                       "FaceTime is using your camera and microphone")
        XCTAssertEqual(SensorNotifier.message(app: nil, sensors: [.camera]), "An app is using your camera")
    }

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

    func testRoundTripsThroughJSON() throws {
        var history = SensorHistory()
        history.update(current: [zoomMic, unknownCamera], now: t0)
        let decoded = try JSONDecoder().decode(SensorHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded.events, history.events)
    }
}

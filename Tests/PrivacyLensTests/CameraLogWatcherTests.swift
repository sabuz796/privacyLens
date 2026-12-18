import AppKit
import XCTest
@testable import PrivacyLens

final class CameraLogWatcherTests: XCTestCase {
    // Real messages from macOS 27.
    let start = "CMIOHardware.cpp:741:CMIODeviceStartStream (38 39)"
    let stop = "CMIOHardware.cpp:802:CMIODeviceStopStream (38 39)"
    let backtrace = "CMIOHardware.cpp:747:CMIODeviceStartStream backtrace 0   CoreMediaIO"
    let peer = "[0x74b1174f00] activating connection: mach=false listener=false peer=true name=com.apple.videoconference.camera.peer[15864].0x74b1174f00"

    private let me = ProcessInfo.processInfo.processIdentifier // a pid that is surely running

    /// What `log stream --style ndjson` prints for a message.
    private func line(_ message: String, pid: pid_t, path: String = "/usr/bin/x") -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "processID": pid, "processImagePath": path, "eventMessage": message, "subsystem": "com.apple.cmio",
        ])
    }

    func testParsesStartAndStop() {
        XCTAssertEqual(CameraLogWatcher.parse(start)?.stream, "38 39")
        XCTAssertEqual(CameraLogWatcher.parse(start)?.started, true)
        XCTAssertEqual(CameraLogWatcher.parse(stop)?.started, false)
    }

    func testIgnoresOtherLines() {
        XCTAssertNil(CameraLogWatcher.parse(backtrace))
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(Data("Filtering the log data using \"subsystem == ...\"".utf8))
        XCTAssertTrue(watcher.streams.isEmpty)
    }

    func testVideoCallHelperIsCreditedToItsClient() {
        // avconferenced (954) serving FaceTime (15864).
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(peer, pid: 954, path: "/usr/libexec/avconferenced"))
        XCTAssertEqual(watcher.clients[954], 15864)
        XCTAssertTrue(watcher.streams.isEmpty)       // connecting isn't using the camera
        XCTAssertNil(CameraLogWatcher.parseClient(start))
    }

    func testHelperKeepsTheAppItStartedFilmingFor() throws {
        // Any running app will do as the one that connects later; Finder always runs.
        let finder = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier)
        let helper = "/usr/libexec/avconferenced"
        let connect = { (pid: pid_t) in "name=com.apple.videoconference.camera.peer[\(pid)].0x1" }
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(connect(finder), pid: 954, path: helper))
        watcher.handle(line(connect(1), pid: 954, path: helper))   // a service, not an app
        XCTAssertEqual(watcher.owner(of: 954), finder)
        watcher.handle(line(connect(15864), pid: 955, path: helper))
        watcher.handle(line(start, pid: 955, path: helper))
        watcher.handle(line(connect(finder), pid: 955, path: helper)) // connects, films nothing
        XCTAssertEqual(watcher.owner(of: 955), 15864)
        watcher.handle(line(stop, pid: 955, path: helper))
        XCTAssertEqual(watcher.owner(of: 955), finder)
        XCTAssertEqual(watcher.owner(of: 1), 1)
    }

    func testOnlyTheWriterOfAMessageIsCredited() {
        let watcher = CameraLogWatcher(start: false)
        // A program that writes someone else's line into its own message, or plays the helper.
        watcher.handle(line("x\n2026-12-12 18:07:35.126 Df Photo Booth[1:b8aee] [com.apple.cmio:] \(start)", pid: me))
        watcher.handle(line(peer, pid: me))
        XCTAssertTrue(watcher.streams.isEmpty)
        XCTAssertTrue(watcher.clients.isEmpty)
        watcher.handle(line(start, pid: me))
        XCTAssertEqual(Array(watcher.streams.keys), [me])
    }

    func testProcessWithoutAnAppIsNotHidden() {
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(start, pid: 1))          // launchd: always running, never an app
        watcher.dropStaleStreams(cameraOn: true)     // and owned by root, so kill(1, 0) is refused
        XCTAssertEqual(watcher.appBundleIDs, [nil])
    }

    func testDeadProcessIsDroppedAtTheNextCheck() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(start, pid: process.processIdentifier))
        watcher.dropStaleStreams(cameraOn: true)
        XCTAssertTrue(watcher.streams.isEmpty)
    }

    func testResponsiblePIDFindsAProcess() {
        XCTAssertGreaterThan(CameraLogWatcher.responsiblePID(ProcessInfo.processInfo.processIdentifier), 0)
    }

    func testTracksStreamsPerProcess() {
        let other = "CMIOHardware.cpp:741:CMIODeviceStartStream (38 40)"
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(start, pid: me)); watcher.handle(line(other, pid: me))
        watcher.handle(line(stop, pid: me))
        XCTAssertEqual(watcher.streams[me].map { Array($0.keys) }, ["38 40"]) // one stream still open
        watcher.handle(line(other.replacingOccurrences(of: "Start", with: "Stop"), pid: me))
        XCTAssertNil(watcher.streams[me])
    }

    func testMissedStopIsRepairedByTheNextUse() {
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(start, pid: me))         // its stop never arrives
        watcher.handle(line(start, pid: me))
        watcher.handle(line(stop, pid: me))
        XCTAssertNil(watcher.streams[me])
    }

    func testWeNoticeWhenTheCommandStops() throws {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", CameraLogWatcher.runWhileParentLives, "sh", "/usr/bin/true"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let ended = expectation(description: "output closed while PrivacyLens still runs")
        output.fileHandleForReading.readabilityHandler = {
            if $0.availableData.isEmpty { $0.readabilityHandler = nil; ended.fulfill() }
        }
        wait(for: [ended], timeout: 5)
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
    }

    func testHelperStopsWhenItsParentGoesAway() throws {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", CameraLogWatcher.runWhileParentLives, "sh", "/bin/sleep", "10"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let start = Date()
        try input.fileHandleForWriting.close()               // what macOS does when the app ends
        _ = try output.fileHandleForReading.readToEnd()      // returns once `sleep` is gone too
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testMissedStopIsDroppedOnceCameraStaysOff() {
        let watcher = CameraLogWatcher(start: false)
        watcher.handle(line(start, pid: me))
        watcher.dropStaleStreams(cameraOn: false)    // start logged just before the camera turns on
        XCTAssertEqual(watcher.streams[me].map { Array($0.keys) }, ["38 39"])
        watcher.dropStaleStreams(cameraOn: true)
        watcher.dropStaleStreams(cameraOn: false)
        XCTAssertEqual(watcher.streams[me].map { Array($0.keys) }, ["38 39"])
        watcher.dropStaleStreams(cameraOn: false)    // off twice in a row: the stop was missed
        XCTAssertTrue(watcher.streams.isEmpty)
    }
}

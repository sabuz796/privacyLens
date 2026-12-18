import AppKit

/// Names the apps using the camera. macOS has no public API for this, but the
/// process that starts or stops a camera stream logs it
/// (`CMIODeviceStartStream (38 39)`: device and stream number), so we follow
/// those messages with `log stream`, as OverSight does. Who wrote one comes from
/// the log's own `processID`, never from the text, which any program can fake.
/// Helper processes are then credited to the app they work for.
/// shortcut: these log lines are undocumented; if a macOS update renames them,
/// nothing matches and the camera falls back to "Unknown app".
final class CameraLogWatcher {
    /// Open camera streams per process: "device stream" → the process it's for, which
    /// for Apple's video-call helper is its client at the start. Main thread only.
    private(set) var streams: [pid_t: [String: pid_t]] = [:]
    /// Apple's video-call helper (avconferenced) → the app that last connected to
    /// it for the camera, e.g. FaceTime.
    private(set) var clients: [pid_t: pid_t] = [:]
    /// Streams that were open at the last check even though the camera was off.
    private var openWhileOff: Set<pid_t> = []
    /// Runs a command until our end of its input pipe closes. macOS closes that when
    /// PrivacyLens ends in any way, even a crash, so `log` is never left behind.
    /// The shell gives up its own copy of the output, so we see it when `log` stops.
    static let runWhileParentLives = #""$@" & exec >&-; read -r _; kill $!"#
    private var lifeline = Pipe()

    init(start: Bool = true) {
        if start { launch() }
    }

    deinit { try? lifeline.fileHandleForWriting.close() }

    /// Bundle IDs of the apps with a camera stream open; helpers map to their app.
    /// Nil for a process that belongs to no app.
    var appBundleIDs: Set<String?> {
        Set(streams.values.flatMap(\.values).map { SensorMonitor.appBundleID(for: $0) })
    }

    /// The app Apple's video-call helper works for, or the process itself. The one
    /// being filmed for wins: others can connect meanwhile without using anything.
    func owner(of pid: pid_t) -> pid_t {
        streams[pid]?.values.first ?? clients[pid] ?? pid
    }

    /// The app that owns a helper process (Safari for a WebKit process), or the
    /// process itself. Undocumented libSystem call; without it helpers stay as they are.
    static func responsiblePID(_ pid: pid_t) -> pid_t {
        typealias Lookup = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), // RTLD_DEFAULT
                                 "responsibility_get_pid_responsible_for_pid") else { return pid }
        let owner = unsafeBitCast(symbol, to: Lookup.self)(pid)
        return owner > 0 ? owner : pid
    }

    /// One line of `log stream --style ndjson`.
    private struct Entry: Decodable {
        let processID: pid_t
        let processImagePath: String
        let eventMessage: String
    }

    /// `("38 39", started)` for a stream start/stop message, nil for anything else
    /// (backtrace messages say "CMIODeviceStartStream backtrace", without the "(").
    static func parse(_ message: String) -> (stream: String, started: Bool)? {
        guard let match = message.prefixMatch(of: #/\S*CMIODevice(Start|Stop)Stream \((\d+ \d+)\)/#) else { return nil }
        return (String(match.2), match.1 == "Start")
    }

    /// The app's PID when one connects to the video-call helper's camera.
    static func parseClient(_ message: String) -> pid_t? {
        message.firstMatch(of: #/\.camera\.peer\[(\d+)\]/#).flatMap { pid_t($0.1) }
    }

    func handle(_ line: Data) {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: line) else { return }
        let pid = entry.processID
        if let (stream, started) = Self.parse(entry.eventMessage) {
            if started {
                streams[pid, default: [:]][stream] = clients[pid] ?? pid
            } else {
                streams[pid]?[stream] = nil
                if streams[pid]?.isEmpty == true { streams[pid] = nil }
            }
        } else if entry.processImagePath == "/usr/libexec/avconferenced",
                  let client = Self.parseClient(entry.eventMessage),
                  // Apple's phone service connects too; don't let it replace an app.
                  clients[pid] == nil || SensorMonitor.appBundleID(for: client) != nil {
            clients[pid] = client
        }
    }

    /// Signal 0 only asks. "Not permitted" means it runs, as another user.
    private static func isRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    /// A missed stop line would blame its app for the next camera use, so a stream
    /// still open at two checks in a row with the camera off is dropped. One check
    /// isn't enough: the start line can arrive just before the camera turns on.
    /// Processes that quit without logging a stop are dropped at once.
    func dropStaleStreams(cameraOn: Bool) {
        streams = streams.filter { Self.isRunning($0.key) }
        clients = clients.filter { Self.isRunning($0.key) && Self.isRunning($0.value) }
        guard !cameraOn else { openWhileOff = []; return }
        streams = streams.filter { !openWhileOff.contains($0.key) }
        openWhileOff = Set(streams.keys)
    }

    private func launch() {
        lifeline = Pipe()
        streams = [:] // after a restart: stops may have been missed
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", Self.runWhileParentLives, "sh", "/usr/bin/log", "stream", "--style", "ndjson", "--predicate",
                             #"(subsystem == "com.apple.cmio" AND (eventMessage CONTAINS "CMIODeviceStartStream (" OR eventMessage CONTAINS "CMIODeviceStopStream (")) OR (subsystem == "com.apple.xpc" AND eventMessage CONTAINS ".camera.peer[")"#]
        let pipe = Pipe()
        process.standardInput = lifeline
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        var buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // Empty means `log` has stopped; left in place, the handler would fire nonstop.
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { self?.restart() }
                return
            }
            buffer += data
            let lines = buffer.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            buffer = Data(lines.last ?? Data())
            let complete = lines.dropLast().map { Data($0) }
            DispatchQueue.main.async { complete.forEach { self?.handle($0) } }
        }
        try? process.run() // On failure the camera simply stays "Unknown app".
    }

    /// Waits a minute: without admin rights `log` stops right away, every time.
    private func restart() {
        try? lifeline.fileHandleForWriting.close() // ends the old shell
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.launch() }
    }
}

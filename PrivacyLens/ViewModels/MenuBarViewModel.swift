import Foundation

/// Drives the menu bar eye: polls mic/camera every 2 s and keeps a saved history.
/// Cost: one CoreAudio + one CoreMediaIO property read per tick; camera apps
/// come from a filtered `log stream` (CameraLogWatcher).
@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published private(set) var history: SensorHistory

    var isInUse: Bool { !history.active.isEmpty }

    private static let defaultsKey = "sensorHistory"
    /// When a sensor was last seen in use; ends events cut off by a quit or crash.
    private static let lastSeenKey = "sensorLastSeen"
    private var timer: Timer?
    private var lastCheck = Date()
    private var cameraCheck = CameraCheck()
    private let cameraLog = CameraLogWatcher()
    /// Keeps App Nap from slowing the timer while no window is open.
    private let activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching camera and microphone use")

    init() {
        history = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(SensorHistory.self, from: $0) } ?? SensorHistory()
        history.closeOpenEvents(lastSeen: UserDefaults.standard.object(forKey: Self.lastSeenKey) as? Date)
        poll()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit {
        timer?.invalidate()
        ProcessInfo.processInfo.endActivity(activity)
    }

    func clearRecent() {
        history.clearRecent()
        save()
    }

    private func poll() {
        let cameraOn = SensorMonitor.isCameraInUse
        cameraLog.dropStaleStreams(cameraOn: cameraOn)
        var current = Set(SensorMonitor.microphoneBundleIDs(owner: cameraLog.owner)
            .map { SensorUse(sensor: .microphone, bundleID: $0) })
        current.formUnion(cameraCheck.uses(cameraOn: cameraOn, apps: cameraLog.appBundleIDs))
        if !current.isEmpty { UserDefaults.standard.set(Date(), forKey: Self.lastSeenKey) }
        // Mutate a copy: touching @Published every tick would redraw the icon every 2 s.
        var next = history
        let now = Date()
        let updated = next.update(current: current, now: now, lastCheck: lastCheck)
        lastCheck = now
        let expired = next.removeExpired(days: UserDefaults.standard.integer(forKey: SensorHistory.daysKey))
        if updated || expired {
            SensorNotifier.notify(from: history, to: next)
            history = next
            save()
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: Self.defaultsKey)
    }
}

import Foundation

/// One app using one sensor (`.microphone` / `.camera`). A nil bundle ID means
/// the app couldn't be identified.
struct SensorUse: Codable, Hashable {
    let sensor: PermissionService
    let bundleID: String?
}

/// Who's using the camera at each check. The camera and the log that names its
/// app don't change at the same moment, neither on start nor on stop, so a camera
/// with no app counts as unknown only when two checks in a row see it.
struct CameraCheck {
    private var wasUnnamed = false

    mutating func uses(cameraOn: Bool, apps: Set<String?>) -> Set<SensorUse> {
        guard cameraOn else { wasUnnamed = false; return [] }
        guard apps.isEmpty else {
            wasUnnamed = false
            return Set(apps.map { SensorUse(sensor: .camera, bundleID: $0) })
        }
        defer { wasUnnamed = true }
        return wasUnnamed ? [SensorUse(sensor: .camera, bundleID: nil)] : []
    }
}

/// One stretch of use: `end == nil` while it's still going.
struct SensorEvent: Codable, Hashable, Identifiable {
    var id = UUID()
    let use: SensorUse
    let start: Date
    var end: Date?
}

/// Turns 2-second snapshots of "who's using what" into start/stop events.
/// Only covers the time PrivacyLens is running — macOS keeps no usage log.
struct SensorHistory: Codable {
    static let limit = 500
    /// Days to keep finished uses (UserDefaults). 0 = until the user clears them.
    static let daysKey = "historyDays"

    /// Newest first.
    private(set) var events: [SensorEvent] = []

    var active: [SensorEvent] { events.filter { $0.end == nil } }
    /// Latest finished use per app and sensor, newest first. An app already
    /// under "In Use Now", or seen earlier, isn't listed again.
    var recent: [SensorEvent] {
        var seen = Set(active.map(\.use))
        return events.filter { $0.end != nil && seen.insert($0.use).inserted }
    }

    /// Applies a snapshot. Returns true if anything changed (so callers save).
    /// After a gap since `lastCheck` (the Mac slept) nobody knows what happened in
    /// between, so uses end at that check and those still going start anew.
    @discardableResult
    mutating func update(current: Set<SensorUse>, now: Date = Date(), lastCheck: Date? = nil) -> Bool {
        var changed = false
        if let lastCheck, now.timeIntervalSince(lastCheck) > 10, !active.isEmpty {
            closeOpenEvents(lastSeen: lastCheck)
            changed = true
        }
        var stillActive = Set<SensorUse>()
        for index in events.indices where events[index].end == nil {
            if current.contains(events[index].use) {
                stillActive.insert(events[index].use)
            } else {
                events[index].end = now
                changed = true
            }
        }
        for use in current.subtracting(stillActive) {
            events.insert(SensorEvent(use: use, start: now), at: 0)
            changed = true
        }
        while events.count > Self.limit, let index = indexToTrim { events.remove(at: index) }
        return changed
    }

    /// The oldest finished event, if possible one whose app used the sensor again
    /// later, so an app's latest use stays. Never one that's still going.
    private var indexToTrim: Int? {
        var seen = Set<SensorUse>()
        let repeated = events.indices.filter { !seen.insert(events[$0].use).inserted }
        return repeated.last { events[$0].end != nil } ?? events.lastIndex { $0.end != nil }
    }

    /// Ends events left open by a previous launch at the last time they were seen,
    /// because nobody was watching after that.
    mutating func closeOpenEvents(lastSeen: Date?) {
        for index in events.indices where events[index].end == nil {
            events[index].end = max(events[index].start, lastSeen ?? events[index].start)
        }
    }

    /// The latest use of a sensor by an app (still going, or most recently ended).
    /// Events are newest first, and one app can't have two open on one sensor.
    func lastUse(of sensor: PermissionService, by bundleID: String) -> SensorEvent? {
        events.first { $0.use == SensorUse(sensor: sensor, bundleID: bundleID) }
    }

    /// One entry per app that has a use now which wasn't going on in `old`.
    func started(since old: SensorHistory) -> [SensorUse] {
        let before = Set(old.active.map(\.use))
        var apps = Set<String?>()
        return active.map(\.use).filter { !before.contains($0) && apps.insert($0.bundleID).inserted }
    }

    /// Drops uses that ended more than `days` ago. Returns true if any did.
    @discardableResult
    mutating func removeExpired(days: Int, now: Date = Date()) -> Bool {
        guard days > 0 else { return false }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let count = events.count
        events.removeAll { $0.end.map { $0 < cutoff } ?? false }
        return events.count != count
    }

    mutating func clearRecent() {
        events.removeAll { $0.end != nil }
    }
}

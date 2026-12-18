import UserNotifications

/// Optional "Safari is using your camera" notifications, off by default.
enum SensorNotifier {
    static let enabledKey = "notifyOnUse"

    /// Says everything the app is using now, so if the camera starts a moment
    /// after the microphone, the second message still names both.
    static func message(app: String?, sensors: Set<PermissionService>) -> String {
        let names = [PermissionService.camera, .microphone].filter(sensors.contains)
            .map { $0.displayName.lowercased() }
        return "\(app ?? "An app") is using your \(names.joined(separator: " and "))"
    }

    /// One message per app that started using something since `old`.
    static func notify(from old: SensorHistory, to new: SensorHistory) {
        guard UserDefaults.standard.bool(forKey: enabledKey) else { return }
        for use in new.started(since: old) {
            let content = UNMutableNotificationContent()
            let sensors = new.active.map(\.use).filter { $0.bundleID == use.bundleID }.map(\.sensor)
            content.title = message(app: use.appName, sensors: Set(sensors))
            // Same ID per app: a new message replaces the app's old one.
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: use.bundleID ?? "unknown", content: content, trigger: nil))
        }
    }
}

import AppKit
import Carbon // keyAELaunchedAsLogInItem
import UserNotifications

/// Keys and defaults for the two icon switches in Settings.
enum IconSettings {
    static let dockKey = "showDockIcon"
    static let menuBarKey = "showMenuBarIcon"

    static func isOn(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// Dock icon, and the quiet start: opened by macOS at login, PrivacyLens shows
/// only its menu bar eye until the user opens the window.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private static var isQuiet = false
    private static var resignedActiveAt = Date.distantPast

    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        Self.refreshDockIcon()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Self.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent) {
            Self.isQuiet = true
            Self.mainWindows.forEach { $0.close() }
            Self.refreshDockIcon()
        } else if NSApp.activationPolicy() == .accessory {
            // Apps without a Dock icon don't come forward by themselves. Wait for the window.
            DispatchQueue.main.async { Self.holdWindowsInFront() }
        }
    }

    /// Without this, macOS shows no banner while PrivacyLens is the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    /// Dock click, or opening the app again from Finder or Spotlight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Self.endQuietStart()
        return true
    }

    func applicationDidResignActive(_ notification: Notification) {
        Self.resignedActiveAt = Date()
    }

    /// Without a Dock icon, clicking the menu bar eye makes macOS hand focus back
    /// to the previous app, which then covers our window. If we were in front
    /// until that click, stay there.
    static func menuBarPanelOpened() {
        guard NSApp.activationPolicy() == .accessory,
              Date().timeIntervalSince(resignedActiveAt) < 1 else { return }
        holdWindowsInFront()
    }

    /// macOS ignores `activate()` at these moments, so float above the other app
    /// while it comes forward. Then back to the normal level, in front, where
    /// other apps can cover it again as usual.
    private static func holdWindowsInFront() {
        NSApp.activate()
        let windows = NSApp.orderedWindows.filter { $0.canBecomeMain && $0.isVisible }.reversed()
        windows.forEach { $0.level = .floating }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            windows.forEach {
                $0.level = .normal
                if $0.isVisible { $0.orderFrontRegardless() } // not if it was closed meanwhile
            }
        }
    }

    static var mainWindows: [NSWindow] {
        NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }
    }

    static func endQuietStart() {
        isQuiet = false
        refreshDockIcon()
    }

    static func refreshDockIcon() {
        let policy: NSApplication.ActivationPolicy = showsDockIcon(
            dock: IconSettings.isOn(IconSettings.dockKey),
            menuBar: IconSettings.isOn(IconSettings.menuBarKey),
            quiet: isQuiet) ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let wasActive = NSApp.isActive
        NSApp.setActivationPolicy(policy)
        if wasActive, !isQuiet { holdWindowsInFront() } // losing the Dock icon sends the app to the back
    }

    /// Without a menu bar icon the Dock icon always shows: it's the only way back in.
    static func showsDockIcon(dock: Bool, menuBar: Bool, quiet: Bool) -> Bool {
        !menuBar || (dock && !quiet)
    }

    /// macOS marks the "open application" event when it starts a login item.
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
    }
}

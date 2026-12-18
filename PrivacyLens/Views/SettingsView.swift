import ServiceManagement
import Sparkle
import SwiftUI
import UserNotifications

struct SettingsView: View {
    let updater: SPUUpdater
    @AppStorage(IconSettings.dockKey) private var showDockIcon = true
    @AppStorage(IconSettings.menuBarKey) private var showMenuBarIcon = true
    @AppStorage(SensorHistory.daysKey) private var historyDays = 0

    var body: some View {
        Form {
            Section {
                Toggle("Show Dock icon", isOn: $showDockIcon)
                    .disabled(showDockIcon && !showMenuBarIcon)
                Toggle("Show menu bar icon", isOn: $showMenuBarIcon)
                    .disabled(showMenuBarIcon && !showDockIcon)
            } footer: {
                Text("At least one icon stays on, so you can always get back to PrivacyLens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LaunchAtLoginToggle()
            } footer: {
                Text("After a restart, PrivacyLens starts without opening its window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                NotificationToggle()
            }
            Section {
                UpdateControls(updater: updater)
            } footer: {
                Text("PrivacyLens asks GitHub for the newest version. It sends nothing about your apps or their permissions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Keep history for", selection: $historyDays) {
                    Text("1 day").tag(1)
                    Text("1 week").tag(7)
                    Text("1 month").tag(30)
                    Text("Until I clear it").tag(0)
                }
            } footer: {
                Text("PrivacyLens keeps up to \(SensorHistory.limit) camera and microphone uses. Deleted ones can't be brought back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: showDockIcon) { AppDelegate.endQuietStart() } // the switch also works after a login start
    }
}

private struct UpdateControls: View {
    let updater: SPUUpdater
    @State private var isAutomatic = false
    @State private var interval: TimeInterval = 0
    private static let day: TimeInterval = 24 * 60 * 60

    var body: some View {
        Toggle("Check for updates automatically", isOn: Binding(
            get: { isAutomatic }, set: { updater.automaticallyChecksForUpdates = $0 }))
            .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { isAutomatic = $0 }
        // Sparkle saves both choices itself. The defaults are in Config/Info.plist.
        Picker("Check every", selection: Binding(
            get: { interval }, set: { updater.updateCheckInterval = $0 })) {
            Text("1 day").tag(Self.day)
            Text("7 days").tag(7 * Self.day)
            Text("30 days").tag(30 * Self.day)
        }
        .disabled(!isAutomatic)
        .onReceive(updater.publisher(for: \.updateCheckInterval)) { interval = $0 }
        Button("Check Now") { updater.checkForUpdates() }
    }
}

/// Used in Settings and in the menu bar panel.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Launch at Login", isOn: Binding(get: { status == .enabled }, set: set))
            // Registered, but switched off in System Settings: the box can't stay on.
            if status == .requiresApproval {
                Label("Blocked by macOS. In Login Items, turn on PrivacyLens in the list with switches.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    .controlSize(.small)
            } else if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // It can also change in the other place, or in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func set(_ on: Bool) {
        let service = SMAppService.mainApp
        failure = nil
        do { try on ? service.register() : service.unregister() } catch { failure = error.localizedDescription }
        status = service.status
    }
}

private struct NotificationToggle: View {
    @AppStorage(SensorNotifier.enabledKey) private var enabled = false
    @State private var status = UNAuthorizationStatus.notDetermined

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Notify when an app uses the camera or microphone",
                   isOn: Binding(get: { enabled && status == .authorized }, set: set))
            if status == .denied {
                Label("Blocked by macOS. Allow notifications for PrivacyLens first.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Notification Settings") {
                    NSWorkspace.shared.open(URL(string:
                        "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!)
                }
                .controlSize(.small)
            }
        }
        .task { await refresh() }
        // It can also change in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await refresh() }
        }
    }

    private func set(_ on: Bool) {
        enabled = on // remembered even if macOS blocks it, so allowing it later is enough
        guard on else { return }
        Task {
            // Asks only the first time; after that it returns the saved answer.
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: .alert)
            await refresh()
        }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

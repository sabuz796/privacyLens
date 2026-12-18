import Sparkle
import SwiftUI

@main
struct PrivacyLensApp: App {
    #if DEBUG
    init() {
        Self.debugSelfCheck()
    }
    #endif

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var sensors = MenuBarViewModel()
    /// Checks GitHub Releases for a new version, offers it and installs it.
    /// Kept whole: it owns the update window's driver.
    private let updaterController = SPUStandardUpdaterController(startingUpdater: true,
                                                                 updaterDelegate: nil, userDriverDelegate: nil)
    private var updater: SPUUpdater { updaterController.updater }
    @AppStorage(IconSettings.menuBarKey) private var showMenuBarIcon = true

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(sensors) // app details show recent mic/camera use
        }
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updater)
            }
            CommandGroup(replacing: .newItem) {
                Button("Refresh Permissions") {
                    NotificationCenter.default.post(name: .privacyLensRefreshRequested, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarView(model: sensors)
        } label: {
            Image(nsImage: .menuBarEye(inUse: sensors.isInUse))
        }
        .menuBarExtraStyle(.window)
        // Also covers dragging the icon out of the menu bar with ⌘.
        .onChange(of: showMenuBarIcon) {
            if !showMenuBarIcon { UserDefaults.standard.set(true, forKey: IconSettings.dockKey) }
            AppDelegate.refreshDockIcon()
        }

        Settings {
            SettingsView(updater: updater)
        }
    }

    #if DEBUG
    /// ponytail: the one runnable check — keeps the service → TCC key /
    /// settings anchor mapping honest. Fails the Debug build if they drift.
    static func debugSelfCheck() {
        for service in PermissionService.allCases {
            assert(!service.displayName.isEmpty, "missing displayName for \(service)")
            assert(!service.symbolName.isEmpty, "missing symbol for \(service)")
            assert(!service.settingsAnchor.isEmpty, "missing settings anchor for \(service)")
            assert(service.tccServiceKey.hasPrefix("kTCCService"), "bad TCC key for \(service)")
        }
        let keys = Set(PermissionService.allCases.map(\.tccServiceKey))
        assert(keys.count == PermissionService.allCases.count, "duplicate TCC service keys")
    }
    #endif
}

/// "Check for Updates…", greyed out while Sparkle can't start a check (one is running).
private struct CheckForUpdatesButton: View {
    let updater: SPUUpdater
    @ObservedObject private var state: CheckState

    init(updater: SPUUpdater) {
        self.updater = updater
        state = CheckState(updater: updater)
    }

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!state.canCheck)
    }

    /// Menu items don't get onReceive reliably, so observe through an object (Sparkle's own pattern).
    final class CheckState: ObservableObject {
        @Published var canCheck = false
        init(updater: SPUUpdater) {
            updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        }
    }
}

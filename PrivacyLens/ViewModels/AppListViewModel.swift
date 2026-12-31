import Foundation

extension Notification.Name {
    static let privacyLensRefreshRequested = Notification.Name("PrivacyLensRefreshRequested")
}

/// Owns the app list, permission statuses, and the Full Disk Access state.
///
/// RAM/CPU budget: background monitoring is a few `stat`s and a look at the app
/// folders per 2 s; a full rescan (reading every app + SQLite, off the main thread)
/// happens only when TCC.db or the set of apps changed, or the user asks for it. A change to
/// locationd's file alone re-reads just that file.
@MainActor
final class AppListViewModel: ObservableObject {
    @Published private(set) var entries: [AppEntry] = []
    @Published private(set) var hasFullDiskAccess = TCCDatabase.hasFullDiskAccess
    @Published private(set) var isLoading = false
    /// The permission list is there but couldn't be read, so `entries` say nothing.
    @Published private(set) var readFailed = false
    /// False on macOS 27+: Camera, Microphone… can't be read (see TCCDatabase.hasUserDatabase).
    @Published private(set) var userDatabaseAvailable = true
    /// Drives the "list updated" toast after a background change.
    @Published var changeAnnouncement: String?

    private var fdaPollTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var tccPollTimer: Timer?
    private var refreshObserver: NSObjectProtocol?
    private var lastKnownModification: Date?
    private var lastKnownLocationModification: Date?
    private var lastKnownAppPaths: Set<String> = []
    /// From the last full read, so a location-only change needs no rescan.
    private var apps: [InstalledApp] = []
    private var records: [TCCRecord]?

    init() {
        refreshObserver = NotificationCenter.default.addObserver(
            forName: .privacyLensRefreshRequested, object: nil, queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
        startTCCPolling()
        Task { await refresh(announce: false) }
    }

    deinit {
        if let refreshObserver { NotificationCenter.default.removeObserver(refreshObserver) }
        fdaPollTask?.cancel()
        toastDismissTask?.cancel()
        tccPollTimer?.invalidate()
    }

    func filteredEntries(matching searchText: String, withFilter filter: PermissionService?) -> [AppEntry] {
        var result = entries
        if let filter {
            result = result.filter { $0.statuses[filter]?.isGranted == true }
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            result = result.filter {
                $0.app.name.localizedStandardContains(query) || $0.app.bundleID.localizedStandardContains(query)
            }
        }
        return result
    }

    /// Called when the window becomes key — cheap dedup: rescans only if
    /// the TCC database or the set of apps changed since the last load.
    func refreshIfTCCChanged() {
        guard hasFullDiskAccess, !isLoading else { return }
        let modified = TCCDatabase.modificationDate
        if (modified != nil && modified != lastKnownModification) || AppScanner.appPaths != lastKnownAppPaths {
            Task { await refresh(announce: false) }
        } else if let modified = TCCDatabase.locationModificationDate, modified != lastKnownLocationModification {
            refreshLocation()
        }
    }

    /// Re-reads only locationd's small file and reuses the last apps and TCC rows.
    private func refreshLocation() {
        lastKnownLocationModification = TCCDatabase.locationModificationDate
        show(locationClients: TCCDatabase.locationClientAuthorization(), announce: false)
    }

    /// Manual refresh (button, ⌘R): always acknowledged with a toast, so the
    /// click feels answered even when nothing changed.
    func refresh() async {
        await refresh(announce: true)
    }

    /// Full read: app folders, both TCC databases and the location file.
    private func refresh(announce: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        let clock = ContinuousClock()
        let start = clock.now
        // Before reading: a change made during the read is then picked up next time.
        lastKnownModification = TCCDatabase.modificationDate
        lastKnownLocationModification = TCCDatabase.locationModificationDate
        lastKnownAppPaths = AppScanner.appPaths

        // Heavy work off the main thread: directory scans + SQLite reads.
        let snapshot = await Task.detached(priority: .userInitiated) { () -> ([InstalledApp], [TCCRecord]?, [String: PermissionStatus]?, Bool) in
            (
                AppScanner.scanInstalledApps(),
                TCCDatabase.fetchRecords(),
                TCCDatabase.locationClientAuthorization(),
                TCCDatabase.hasUserDatabase
            )
        }.value

        let (scannedApps, scannedRecords, locationClients, userDatabase) = snapshot
        apps = scannedApps
        records = scannedRecords
        userDatabaseAvailable = userDatabase
        hasFullDiskAccess = TCCDatabase.hasFullDiskAccess
        let failedBefore = readFailed
        readFailed = hasFullDiskAccess && records == nil
        // A first failure may be a write in progress: read again at the next poll.
        // Only once, so a lasting failure doesn't rescan every 2 s.
        if readFailed && !failedBefore { lastKnownModification = nil }

        show(locationClients: locationClients, announce: announce)

        // Keep the spinner alive at least ~350 ms so a manual refresh is
        // always visibly acknowledged, even on an instant scan.
        let elapsed = clock.now - start
        if elapsed < .milliseconds(350) {
            try? await Task.sleep(for: .milliseconds(350) - elapsed)
        }
        isLoading = false

        startFDAPollingIfNeeded()
    }

    /// Builds `entries` from the last read. Without `announce`, the toast
    /// appears only if something in the list changed.
    private func show(locationClients: [String: PermissionStatus]?, announce: Bool) {
        let previous = entries
        entries = apps.map { app in
            let permissions: ResolvedPermissions
            if hasFullDiskAccess, let records {
                permissions = PermissionResolver.resolve(
                    for: app,
                    records: records,
                    locationClients: locationClients,
                    userDatabaseAvailable: userDatabaseAvailable
                )
            } else {
                // No data: the UI explains what to grant, or that reading failed.
                permissions = ResolvedPermissions()
            }
            return AppEntry(app: app, permissions: permissions)
        }

        if hasFullDiskAccess, !readFailed, announce || (!previous.isEmpty && entries != previous) {
            changeAnnouncement = "List updated"
            toastDismissTask?.cancel()
            toastDismissTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self?.changeAnnouncement = nil
            }
        }
    }

    /// Live monitoring every 2 s — negligible cost. The moment a modification
    /// date moves or an app comes or goes, the list rescans; a toast appears if it changed.
    private func startTCCPolling() {
        guard tccPollTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshIfTCCChanged()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tccPollTimer = timer
    }

    /// While Full Disk Access is missing, poll quietly — the moment the user
    /// flips the toggle in System Settings, load the real data.
    private func startFDAPollingIfNeeded() {
        guard !hasFullDiskAccess, fdaPollTask == nil else { return }
        fdaPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self else { return }
                let granted = TCCDatabase.hasFullDiskAccess
                if granted != self.hasFullDiskAccess {
                    self.hasFullDiskAccess = granted
                    if granted {
                        self.fdaPollTask?.cancel()
                        self.fdaPollTask = nil
                        await self.refresh()
                    }
                }
            }
        }
    }
}

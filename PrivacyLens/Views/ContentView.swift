import SwiftUI

/// Sidebar (searchable, filterable app list) + detail (per-app permission rows).
struct ContentView: View {
    @StateObject private var viewModel = AppListViewModel()
    @EnvironmentObject private var sensors: MenuBarViewModel
    @State private var searchText = ""
    @State private var selection: String?
    @State private var permissionFilter: PermissionService?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .frame(minWidth: 860, minHeight: 540)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.refreshIfTCCChanged()
        }
    }

    /// macOS 27 hides Camera/Microphone grants, so those filters fall back to
    /// the apps the menu bar has seen using the sensor.
    private var seenSensorFilter: PermissionService? {
        guard let permissionFilter, [.microphone, .camera].contains(permissionFilter),
              viewModel.hasFullDiskAccess, !viewModel.userDatabaseAvailable else { return nil }
        return permissionFilter
    }

    /// Why the list of apps seen using the sensor is empty, in line with the menu bar's history.
    private var seenSensorNote: String {
        guard let sensor = seenSensorFilter else { return "" }
        return sensors.history.events.contains { $0.use == SensorUse(sensor: sensor, bundleID: nil) }
            ? " The history has uses by an unknown app."
            : " The history shows no listed app using it."
    }

    private var filteredEntries: [AppEntry] {
        if let sensor = seenSensorFilter {
            return viewModel.filteredEntries(matching: searchText, withFilter: nil)
                .filter { sensors.history.lastUse(of: sensor, by: $0.id) != nil }
        }
        return viewModel.filteredEntries(matching: searchText, withFilter: permissionFilter)
    }

    /// The app the user picked, or the first visible one while a search or filter
    /// hides it. The pick itself is kept, so it comes back when the list does.
    private var visibleSelection: String? {
        let ids = filteredEntries.map(\.id)
        return ids.first { $0 == selection } ?? ids.first
    }

    private var sidebar: some View {
        // Ignores nil: the list clears its selection when the selected row is hidden.
        List(selection: Binding(get: { visibleSelection }, set: { if let id = $0 { selection = id } })) {
            ForEach(filteredEntries) { entry in
                AppRowView(entry: entry)
                    .tag(entry.id)
                    .contextMenu {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([entry.app.path])
                        }
                        Button("Open \(entry.app.name)") {
                            Task {
                                try? await NSWorkspace.shared.openApplication(
                                    at: entry.app.path,
                                    configuration: NSWorkspace.OpenConfiguration()
                                )
                            }
                        }
                    }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if viewModel.entries.isEmpty {
                if viewModel.isLoading {
                    ProgressView("Scanning applications…")
                } else {
                    ContentUnavailableView("No Apps Found", systemImage: "app.dashed")
                }
            } else if filteredEntries.isEmpty {
                if permissionFilter != nil, !viewModel.hasFullDiskAccess {
                    // Nothing was read yet, so neither macOS nor the apps are to blame.
                    ContentUnavailableView("Full Disk Access Needed", systemImage: "lock.shield",
                                           description: Text("Filters work once PrivacyLens can read the permission list."))
                } else if permissionFilter != nil, viewModel.readFailed {
                    ContentUnavailableView("Can't Filter", systemImage: "exclamationmark.triangle",
                                           description: Text("PrivacyLens couldn't read the permission list."))
                } else if searchText.isEmpty, let permissionFilter,
                   viewModel.entries.contains(where: { $0.statuses[permissionFilter] == .unavailable }) {
                    // Empty because it can't be read, not because no app has access.
                    ContentUnavailableView {
                        Label("Can't Read \(permissionFilter.displayName) Access", systemImage: "eye.slash")
                    } description: {
                        Text(permissionFilter.isUserScoped
                             ? "This version of macOS doesn't let apps read \(permissionFilter.displayName) permissions." + seenSensorNote
                             : "PrivacyLens couldn't read the \(permissionFilter.displayName) list.")
                    } actions: {
                        Button("Open \(permissionFilter.displayName) Settings") {
                            NSWorkspace.shared.open(permissionFilter.settingsURL)
                        }
                    }
                } else if searchText.isEmpty, let permissionFilter {
                    ContentUnavailableView("No Apps with \(permissionFilter.displayName)",
                                           systemImage: permissionFilter.symbolName)
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                FilterChipsView(selected: $permissionFilter)
                if let sensor = seenSensorFilter, !filteredEntries.isEmpty {
                    Text("Apps seen using the \(sensor.displayName.lowercased()) while PrivacyLens was running. macOS doesn't show the full list.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                Divider().padding(.top, 4)
            }
            .background(.ultraThinMaterial)
        }
        .searchable(text: $searchText, placement: .sidebar, prompt: "Search apps or bundle IDs")
        .navigationSplitViewColumnWidth(min: 260, ideal: 310, max: 400)
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            if !viewModel.hasFullDiskAccess {
                FDARequiredView()
            } else if viewModel.readFailed {
                ContentUnavailableView {
                    Label("Couldn't Read the Permission List", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("This says nothing about what your apps are allowed to do. Try again, or check System Settings > Privacy & Security. If it keeps happening, a macOS update may have changed the list.")
                } actions: {
                    Button("Try Again") { Task { await viewModel.refresh() } }
                }
            } else if let id = visibleSelection, let entry = filteredEntries.first(where: { $0.id == id }) {
                PermissionDetailView(entry: entry)
            } else {
                ContentUnavailableView(
                    "Select an App",
                    systemImage: "shield.lefthalf.filled",
                    description: Text("Choose an app to inspect its privacy permissions.")
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { reportButton }
            ToolbarItem(placement: .primaryAction) { refreshButton }
        }
        .overlay(alignment: .top) {
            if let announcement = viewModel.changeAnnouncement {
                ToastView(text: announcement)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: viewModel.changeAnnouncement)
    }

    private var refreshButton: some View {
        Button {
            Task { await viewModel.refresh() }
        } label: {
            if viewModel.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Label("Refresh Permissions", systemImage: "arrow.clockwise")
            }
        }
        .disabled(viewModel.isLoading)
        .help("Refresh permissions (⌘R)")
    }

    private var reportButton: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "https://github.com/sabuz796/privacyLens/issues/new")!)
        } label: {
            Label("Report an Issue", systemImage: "exclamationmark.bubble")
        }
        .help("Report an issue on GitHub")
    }
}

/// Quick filter: show only apps granted a specific sensitive permission.
struct FilterChipsView: View {
    @Binding var selected: PermissionService?

    var body: some View {
        // Wraps instead of scrolling sideways, so every filter stays visible.
        FlowLayout(spacing: 6) {
            chip("All", service: nil)
            ForEach(PermissionService.notable) { service in
                chip(service.displayName, service: service)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func chip(_ title: String, service: PermissionService?) -> some View {
        Button {
            withAnimation(.snappy) { selected = service }
        } label: {
            HStack(spacing: 4) {
                if let service {
                    Image(systemName: service.symbolName)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                selected == service
                    ? Color.accentColor.opacity(0.18)
                    : Color(nsColor: .quaternaryLabelColor).opacity(0.5),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected == service ? Color.accentColor : Color.secondary)
        .accessibilityLabel(selected == service ? "\(title) filter, on" : "\(title) filter, off")
    }
}

/// Left-aligned rows that wrap to the next line when the width runs out.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width += spacing + size.width
                rows[rows.count - 1].height = max(last.height, size.height)
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}

/// Brief banner confirming a background refresh picked up changes.
struct ToastView: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "arrow.triangle.2.circlepath")
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.quaternary))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

import SwiftUI

/// Per-app permission list. Clicking any row deep-links into the matching
/// System Settings → Privacy & Security pane.
struct PermissionDetailView: View {
    let entry: AppEntry

    @EnvironmentObject private var sensors: MenuBarViewModel
    @State private var showsNotRequested = false
    @State private var showsUnavailable = false

    private func status(_ service: PermissionService) -> PermissionStatus {
        entry.statuses[service] ?? .unknown
    }

    private func services(_ include: (PermissionStatus) -> Bool) -> [PermissionService] {
        PermissionService.allCases.filter { include(status($0)) }
    }

    /// Granted, denied or unclear: the decisions worth reading. Shown first.
    private var decided: [PermissionService] { services { $0 != .notRequested && $0 != .unavailable } }
    private var notRequested: [PermissionService] { services { $0 == .notRequested } }
    private var unavailable: [PermissionService] { services { $0 == .unavailable } }

    var body: some View {
        List {
            Section {
                header
                    .listRowSeparator(.hidden)
            }
            Section {
                ForEach(decided) { row($0) }
                // Seen by the menu bar monitor: proof of access even where macOS
                // won't let us read the permission itself.
                ForEach([PermissionService.microphone, .camera]) { sensor in
                    if let use = sensors.history.lastUse(of: sensor, by: entry.app.bundleID) {
                        SensorUseRowView(event: use)
                    }
                }
                if !notRequested.isEmpty {
                    DisclosureGroup(isExpanded: $showsNotRequested) {
                        ForEach(notRequested) { row($0) }
                    } label: {
                        Text("Not Requested (\(notRequested.count))")
                            .togglesOnClick($showsNotRequested)
                    }
                    .foregroundStyle(.secondary)
                }
                if !unavailable.isEmpty {
                    DisclosureGroup(isExpanded: $showsUnavailable) {
                        Text("PrivacyLens can't read these permissions on this Mac. Click one to check it in System Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(unavailable) { row($0) }
                    } label: {
                        Label("Check in System Settings (\(unavailable.count))", systemImage: "eye.slash")
                            .togglesOnClick($showsUnavailable)
                    }
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text("Privacy Permissions")
            }
            // A plain row, not a section footer: macOS list footers truncate to one line.
            Text("Click a permission to open its pane in System Settings → Privacy & Security. PrivacyLens matches permissions by the ID each app gives itself.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
        }
        .listStyle(.inset)
        .navigationTitle(entry.app.name)
    }

    /// Only claims what was checked: "No permissions allowed" would be false for an
    /// app with Automation, or when Camera, Microphone… couldn't be read at all.
    private var allowedSummary: String {
        if unavailable.isEmpty {
            return entry.grantedCount == 0
                ? "None of the \(PermissionService.allCases.count) permissions PrivacyLens checks"
                : "\(entry.grantedCount) of \(PermissionService.allCases.count) permissions allowed"
        }
        let readable = PermissionService.allCases.count - unavailable.count
        return "\(entry.grantedCount) of \(readable) readable permissions allowed"
    }

    private func row(_ service: PermissionService) -> some View {
        PermissionRowView(service: service, status: status(service),
                          timestamp: entry.permissions.timestamps[service])
    }

    private var header: some View {
        HStack(spacing: 14) {
            AppIconView(path: entry.app.path)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.app.name)
                    .font(.title2.weight(.semibold))
                Text(entry.app.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text(allowedSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if entry.riskLevel != .none {
                    HStack(spacing: 4) {
                        Image(systemName: entry.riskLevel.symbolName)
                            .foregroundStyle(entry.riskLevel.tint)
                        Text(entry.riskLevel.label) // in the text colour: tinted, it's too pale to read
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(entry.riskLevel.tint.opacity(0.12), in: Capsule())
                    .help("This app holds a powerful combination of permissions.")
                }
            }

            Spacer()
        }
        .padding(.vertical, 6)
    }
}

/// One permission row, clickable → System Settings.
struct PermissionRowView: View {
    let service: PermissionService
    let status: PermissionStatus
    var timestamp: Date?

    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(service.settingsURL)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: service.symbolName)
                    .frame(width: 22)
                    .foregroundStyle(status.tint)

                VStack(alignment: .leading, spacing: 1) {
                    Text(service.displayName)
                        .font(.body)
                        .foregroundStyle(.primary)
                    // The badge already says the status; the caption only adds when.
                    if let timestamp {
                        Text(timestamp.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                // Rows inside the "Not Requested" / "Check in System Settings" groups don't repeat it.
                if status != .notRequested && status != .unavailable {
                    StatusBadge(status: status)
                }

                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(Color.accentColor)
                    .opacity(isHovering ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(service.displayName): \(status.caption(timestamp: timestamp))")
        .accessibilityHint("Opens the matching pane in System Settings.")
    }
}

/// "Used Microphone · 5 min ago", clickable → that sensor's System Settings pane.
struct SensorUseRowView: View {
    let event: SensorEvent

    var body: some View {
        let sensor = event.use.sensor
        Button {
            NSWorkspace.shared.open(sensor.settingsURL)
        } label: {
            // Re-render once a minute so the relative time stays true.
            TimelineView(.everyMinute) { _ in
                HStack(spacing: 12) {
                    Image(systemName: sensor.symbolName + ".fill")
                        .frame(width: 22)
                        .foregroundStyle(event.end == nil ? .red : .secondary)
                    Text("Used \(sensor.displayName)")
                    Spacer()
                    Text(timeText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(event.end == nil ? .red : .secondary)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Used \(sensor.displayName), \(timeText)")
        .accessibilityHint("Opens the matching pane in System Settings.")
        .help("Seen by PrivacyLens while it was running.")
    }

    private var timeText: String {
        guard let end = event.end else { return "Now" }
        return Date().timeIntervalSince(end) < 60
            ? "Just now"
            : end.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }
}

struct StatusBadge: View {
    let status: PermissionStatus

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.symbolName)
                .imageScale(.small)
                .foregroundStyle(status.tint)
            Text(status.label)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(status.tint.opacity(0.12), in: Capsule())
    }
}

private extension View {
    /// DisclosureGroup only reacts to its arrow; make the whole row open and close it.
    func togglesOnClick(_ isExpanded: Binding<Bool>) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation { isExpanded.wrappedValue.toggle() } }
    }
}

import SwiftUI

/// The panel under the menu bar eye: who's using the mic/camera now, and recently.
struct MenuBarView: View {
    @ObservedObject var model: MenuBarViewModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("In Use Now") {
                if model.history.active.isEmpty {
                    placeholder("Nothing is using the microphone or camera")
                } else {
                    ForEach(model.history.active) { SensorEventRow(event: $0) }
                }
            }

            Divider()

            section("Recent", trailing: model.history.recent.isEmpty ? nil : Button("Clear") { model.clearRecent() }) {
                if model.history.recent.isEmpty {
                    placeholder("Nothing in the history")
                } else {
                    // Re-render once a minute so "1 min ago" stays true.
                    TimelineView(.everyMinute) { timeline in
                        ScrollView {
                            VStack(spacing: Self.rowSpacing) {
                                ForEach(model.history.recent) { SensorEventRow(event: $0, now: timeline.date) }
                            }
                        }
                        // The menu bar panel squeezes flexible views to zero
                        // height, so give the list an explicit one (max 240 pt).
                        .frame(height: listHeight(rows: model.history.recent.count))
                    }
                }
            }

            Divider()

            LaunchAtLoginToggle()
                .toggleStyle(.checkbox)

            HStack {
                Button("Open PrivacyLens", action: openMainWindow)
                Button("Settings…") {
                    dismiss()
                    openSettings()
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 320)
        .onAppear { AppDelegate.menuBarPanelOpened() }
    }

    private func section(_ title: String, trailing: Button<Text>? = nil,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let trailing { trailing.buttonStyle(.link).font(.caption) }
            }
            content()
        }
    }

    static let rowHeight: CGFloat = 22
    static let rowSpacing: CGFloat = 6

    private func listHeight(rows: Int) -> CGFloat {
        min(CGFloat(rows) * (Self.rowHeight + Self.rowSpacing) - Self.rowSpacing, 240)
    }

    private func placeholder(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    /// Bring the existing window forward; only open a new one if it was closed.
    private func openMainWindow() {
        dismiss()
        AppDelegate.endQuietStart()
        if let window = AppDelegate.mainWindows.first(where: { $0.isVisible || $0.isMiniaturized }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate()
    }
}

private struct SensorEventRow: View {
    let event: SensorEvent
    /// Passed in so the row changes every minute; SwiftUI skips rows whose input is the same.
    var now = Date()

    private var appName: String { event.use.appName ?? "Unknown app" }

    private var timeText: String {
        guard let end = event.end else { return "Now" }
        return now.timeIntervalSince(end) < 60
            ? "Just now"
            : end.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let appURL = event.use.appURL {
                    AppIconView(path: appURL)
                } else {
                    Image(systemName: "questionmark.app.dashed").resizable().foregroundStyle(.secondary)
                }
            }
            .frame(width: 22, height: 22)

            Text(appName).lineLimit(1)
            Spacer(minLength: 6)
            Image(systemName: event.use.sensor.symbolName + ".fill")
                .foregroundStyle(event.end == nil ? .red : .secondary)
                .help(event.use.sensor.displayName)
            Text(timeText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(event.end == nil ? .red : .secondary)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .frame(height: MenuBarView.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(appName), \(event.use.sensor.displayName), \(timeText)")
    }
}

extension NSImage {
    /// Menu bar icon. Plain eye is a template (macOS tints it). The in-use
    /// variant can't be a template — that would strip the red — so it's drawn
    /// per appearance: eye in the menu bar's text color, `!` badge in red.
    static func menuBarEye(inUse: Bool) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let eye = NSImage(systemSymbolName: "eye", accessibilityDescription: "PrivacyLens")!
            .withSymbolConfiguration(config)!
        guard inUse else {
            eye.isTemplate = true
            return eye
        }

        let badge = NSImage(systemSymbolName: "exclamationmark.circle.fill",
                            accessibilityDescription: nil)!
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed])))!
        let size = NSSize(width: eye.size.width + 4, height: max(eye.size.height, 16))
        let image = NSImage(size: size, flipped: false) { _ in
            let eyeRect = NSRect(x: 0, y: (size.height - eye.size.height) / 2,
                                 width: eye.size.width, height: eye.size.height)
            // Tint the template symbol with the current appearance's label color.
            let tinted = NSImage(size: eye.size, flipped: false) { rect in
                eye.draw(in: rect)
                NSColor.labelColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: eyeRect)
            badge.draw(in: NSRect(x: size.width - badge.size.width, y: size.height - badge.size.height,
                                  width: badge.size.width, height: badge.size.height))
            return true
        }
        image.accessibilityDescription = "PrivacyLens: microphone or camera in use"
        return image
    }
}

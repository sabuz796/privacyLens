import Foundation

/// Scans well-known application directories for installed apps.
enum AppScanner {
    private static var directories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            home.appendingPathComponent("Applications"),
        ]
        // Utilities, and the folders some apps install into, are one level below.
        return roots.flatMap { root in [root] + contents(of: root).filter { $0.hasDirectoryPath && $0.pathExtension != "app" } }
    }

    /// Hidden items too: macOS marks Safari's entry in Applications as hidden.
    private static func contents(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    }

    /// The name Finder shows ("Voice Memos", not "VoiceMemos"), minus ".app" if it shows extensions.
    static func displayName(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    static func scanInstalledApps() -> [InstalledApp] {
        var byBundleID: [String: InstalledApp] = [:]
        let ownBundleID = Bundle.main.bundleIdentifier

        for directory in directories {
            for url in contents(of: directory) where url.pathExtension == "app" {
                guard let app = makeApp(from: url), app.bundleID != ownBundleID else { continue }
                if byBundleID[app.bundleID] == nil {
                    byBundleID[app.bundleID] = app // first directory wins
                }
            }
        }

        return byBundleID.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Changes when an app is added or removed: the cheap signal for a new scan.
    /// An app still being copied counts once its Info.plist is there.
    static var appPaths: Set<String> {
        Set(directories.flatMap(contents).filter { $0.pathExtension == "app" }.map(\.path).filter(hasInfoPlist))
    }

    /// iPhone and iPad apps keep it in the app that `WrappedBundle` links to.
    static func hasInfoPlist(_ app: String) -> Bool {
        ["/Contents/Info.plist", "/WrappedBundle/Info.plist"].contains { FileManager.default.fileExists(atPath: app + $0) }
    }

    private static func makeApp(from url: URL) -> InstalledApp? {
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier, !bundleID.isEmpty else { return nil }

        return InstalledApp(bundleID: bundleID, name: displayName(of: url), path: url)
    }
}

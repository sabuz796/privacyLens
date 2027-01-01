import AppKit
import CoreAudio
import CoreMediaIO

/// Live microphone / camera usage, read from public CoreAudio and CoreMediaIO
/// properties. Reading them needs no mic or camera permission.
enum SensorMonitor {
    /// Bundle IDs of the apps recording from any microphone right now
    /// (CoreAudio process objects, macOS 14+). Nil for one that can't be identified.
    /// `owner` maps Apple's video-call helper to the app it works for.
    static func microphoneBundleIDs(owner: (pid_t) -> pid_t) -> Set<String?> {
        let processes: [AudioObjectID] = audioArray(AudioObjectID(kAudioObjectSystemObject),
                                                    kAudioHardwarePropertyProcessObjectList)
        var result = Set<String?>()
        for process in processes where audioValue(process, kAudioProcessPropertyIsRunningInput, as: UInt32.self) == 1 {
            let pid = audioValue(process, kAudioProcessPropertyPID, as: pid_t.self) ?? -1
            guard isMicrophoneUse(executable: executablePath(pid)) else { continue }
            result.insert(appBundleID(for: owner(pid)) ?? audioBundleID(process))
        }
        return result
    }

    /// macOS's media controls count as recording, but the microphone dot stays off:
    /// they most likely listen to the Mac's own sound. Told by their place in /System,
    /// which only macOS can write to: any app can give itself their bundle ID.
    static func isMicrophoneUse(executable: String?) -> Bool {
        executable?.hasPrefix("/System/Library/CoreServices/MediaRemoteUIService.app/") != true
    }

    /// Where a process's program is on disk, as macOS itself reports it.
    static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN)) // PROC_PIDPATHINFO_MAXSIZE
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// The app a process belongs to: its owner (Safari for a WebKit process,
    /// Terminal for a command-line tool), else the process itself.
    static func appBundleID(for pid: pid_t) -> String? {
        let app = NSRunningApplication(processIdentifier: CameraLogWatcher.responsiblePID(pid))
            ?? NSRunningApplication(processIdentifier: pid)
        return app?.bundleIdentifier.map { parentBundleID($0) }
    }

    /// True while any camera is streaming to any process.
    static var isCameraInUse: Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return false }

        address.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        return devices.contains { device in
            var running: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size),
                                             &used, &running) == noErr && running != 0
        }
    }

    /// Browsers and Electron apps record from helper processes
    /// (`com.google.Chrome.helper`) — attribute those to the parent app. Only if
    /// that app exists: some apps have "helper" in their own ID.
    static func parentBundleID(_ bundleID: String, isInstalled: (String) -> Bool = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
    }) -> String {
        let parts = bundleID.split(separator: ".")
        guard let helper = parts.firstIndex(where: { $0.lowercased().contains("helper") }), helper > 1 else {
            return bundleID
        }
        let parent = parts[..<helper].joined(separator: ".")
        return isInstalled(parent) ? parent : bundleID
    }

    // MARK: CoreAudio plumbing

    /// CoreAudio's own name for a process, for daemons that belong to no app.
    private static func audioBundleID(_ process: AudioObjectID) -> String? {
        let id = audioValue(process, kAudioProcessPropertyBundleID, as: Unmanaged<CFString>.self)?
            .takeRetainedValue() as String?
        return id?.isEmpty == false ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func audioValue<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                      as: T.Type) -> T? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }

    private static func audioArray(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}

extension SensorUse {
    var appURL: URL? {
        bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    /// Nil when the app couldn't be identified.
    var appName: String? {
        appURL.map(AppScanner.displayName) ?? bundleID
    }
}

import AppKit
import ApplicationServices
import IOBluetooth
import NotchNookCore

/// Noise control for connected AirPods.
///
/// Reading uses IOBluetoothDevice's private `listeningMode` (KVC, guarded by `responds(to:)`).
/// Writing that property doesn't reach the AirPods on current macOS, so switching goes
/// through Control Center's Sound panel with Accessibility, off the main thread.
@MainActor
final class AirPodsControl: ObservableObject {
    @Published private(set) var name: String?
    @Published private(set) var modes: [ListeningMode] = []
    @Published private(set) var mode: ListeningMode?
    /// Battery percent (the lower bud for earbuds), if the AirPods report it.
    @Published private(set) var battery: Int?
    /// Set when switching failed, e.g. Accessibility not granted yet.
    @Published private(set) var problem: String?

    private var device: IOBluetoothDevice?
    private static let queue = DispatchQueue(label: "NotchNook.airpods")

    /// Look for connected headphones with noise control. Cheap; call when the drawer opens.
    func refresh() {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        for d in paired where d.isConnected() {
            let available = ListeningMode.available(
                anc: Self.int(d, "isANCSupported") == 1,
                transparency: Self.int(d, "isTransparencySupported") == 1,
                productID: Self.int(d, "productID") ?? 0
            )
            guard !available.isEmpty else { continue }
            device = d
            name = d.name
            modes = available
            // Often reads 0 on newer macOS; keep the mode the AirPods last reported then.
            if let read = Self.int(d, "listeningMode").flatMap(ListeningMode.init(rawValue:)) { mode = read }
            battery = Battery.headphoneLevel(left: Self.int(d, "batteryPercentLeft") ?? 0,
                                             right: Self.int(d, "batteryPercentRight") ?? 0,
                                             single: Self.int(d, "batteryPercentSingle") ?? 0,
                                             combined: Self.int(d, "batteryPercentCombined") ?? 0)
            return
        }
        device = nil
        name = nil
        battery = nil
        modes = []
        mode = nil
    }

    func set(_ newMode: ListeningMode) {
        problem = nil
        let previous = mode
        mode = newMode   // optimistic
        viaSoundPanel(newMode, previous: previous)
    }

    private func viaSoundPanel(_ newMode: ListeningMode, previous: ListeningMode?) {
        guard ControlCenterSound.isTrusted(prompt: true) else {
            mode = previous
            problem = "Allow Notch Nook in Accessibility to switch modes"
            return
        }
        Self.queue.async {
            let ok = ControlCenterSound.press(mode: newMode.name)
            DispatchQueue.main.async {
                if !ok {
                    self.mode = previous
                    self.problem = "Couldn't reach the Sound menu"
                }
            }
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func int(_ device: IOBluetoothDevice, _ key: String) -> Int? {
        let obj = device as NSObject
        guard obj.responds(to: NSSelectorFromString(key)) else { return nil }
        return (obj.value(forKey: key) as? NSNumber)?.intValue
    }
}

/// Opens the Sound menu-bar panel, presses the named listening mode, closes it.
/// Blocking; call off the main thread (always on AirPodsControl's queue, so the cache is safe).
enum ControlCenterSound {
    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// The Sound menu-bar item, found once (scanning every app is the slow part).
    nonisolated(unsafe) private static var soundItem: AXUIElement?

    static func press(mode name: String) -> Bool {
        let start = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(start) * 1000) }

        if soundItem.map({ (attr($0, kAXRoleAttribute) as String?) == nil }) ?? true { soundItem = findSoundItem() }
        guard let sound = soundItem else { trace("Sound menu-bar item not found; is Sound shown in the menu bar?"); return false }

        AXUIElementPerformAction(sound, kAXPressAction as CFString)
        defer { AXUIElementPerformAction(sound, kAXPressAction as CFString) }   // close the panel

        var expanded = false
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if let rows = panelRows(under: sound) {
                let titled = rows.map { SoundPanel.Row(role: attr($0, kAXRoleAttribute) ?? "", title: label($0)) }
                if let i = SoundPanel.modeIndex(name, in: titled) {
                    let result = AXUIElementPerformAction(rows[i], kAXPressAction as CFString)
                    trace("switched to %@ in %d ms (AXError %d)", name, ms(), result.rawValue)
                    return result == .success
                }
                // AirPods row collapsed: its disclosure triangle reveals the modes.
                if !expanded, let triangle = rows.first(where: {
                    (attr($0, kAXRoleAttribute) as String?) == "AXDisclosureTriangle"
                        && (attr($0, "AXIdentifier") as String? ?? "").localizedCaseInsensitiveContains("airpods") }) {
                    AXUIElementPerformAction(triangle, kAXPressAction as CFString)
                    expanded = true
                }
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        trace("'%@' not found in the Sound panel after %d ms", name, ms())
        return false
    }

    /// Rows of the open Sound panel's scroll area (device list, listening modes, ...).
    private static func panelRows(under sound: AXUIElement) -> [AXUIElement]? {
        var pid: pid_t = 0
        AXUIElementGetPid(sound, &pid)
        let ccPid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier
        for owner in Set([pid, ccPid ?? pid]) {
            let windows: [AXUIElement] = attr(AXUIElementCreateApplication(owner), kAXWindowsAttribute) ?? []
            for w in windows {
                if let area = first(role: "AXScrollArea", in: w, depth: 0) {
                    let rows: [AXUIElement] = attr(area, kAXChildrenAttribute) ?? []
                    if !rows.isEmpty { return rows }
                }
            }
        }
        return nil
    }

    /// The Sound icon. Older macOS: Control Center's AXExtrasMenuBar. Newer: MenuBarAgent,
    /// with each icon wrapped in an AXGroup.
    private static func findSoundItem() -> AXUIElement? {
        let preferred = ["com.apple.MenuBarAgent", "com.apple.controlcenter"]
        let apps = NSWorkspace.shared.runningApplications.sorted {
            (preferred.firstIndex(of: $0.bundleIdentifier ?? "") ?? 99) < (preferred.firstIndex(of: $1.bundleIdentifier ?? "") ?? 99)
        }
        for app in apps {
            let owner = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(owner, 0.3)
            guard let extras: AXUIElement = attr(owner, "AXExtrasMenuBar") else { continue }
            let top: [AXUIElement] = attr(extras, kAXChildrenAttribute) ?? []
            for e in top.flatMap({ [$0] + (attr($0, kAXChildrenAttribute) ?? []) })
            where (attr(e, kAXRoleAttribute) as String?) == "AXMenuBarItem"
                && (attr(e, "AXIdentifier") as String?) == "com.apple.menuextra.sound" {
                return e
            }
        }
        return nil
    }

    private static func first(role: String, in e: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 6 else { return nil }
        if (attr(e, kAXRoleAttribute) as String?) == role { return e }
        let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) ?? []
        for k in kids { if let hit = first(role: role, in: k, depth: depth + 1) { return hit } }
        return nil
    }

    private static func label(_ e: AXUIElement) -> String {
        (attr(e, kAXTitleAttribute) as String?).flatMap { $0.isEmpty ? nil : $0 } ?? attr(e, kAXDescriptionAttribute) ?? ""
    }

    private static func attr<T>(_ e: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

/// Appends a line to ~/Library/Logs/NotchNook.log, for when AirPods switching misbehaves.
func trace(_ format: String, _ args: CVarArg...) {
    let line = String(format: format, arguments: args)
    NSLog("NotchNook: %@", line)
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NotchNook.log")
    let data = Data("\(Date()) \(line)\n".utf8)
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
    else { try? data.write(to: url) }
}

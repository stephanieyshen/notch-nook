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
            let raw = Self.int(d, "listeningMode")
            mode = raw.flatMap(ListeningMode.init(rawValue:))
            trace("%@: listeningMode raw=%@", d.name ?? "?", raw.map(String.init) ?? "unreadable")
            return
        }
        device = nil
        name = nil
        modes = []
        mode = nil
    }

    func set(_ newMode: ListeningMode) {
        problem = nil
        let trusted = ControlCenterSound.isTrusted(prompt: true)
        trace("switch to %@ (accessibility trusted=%d)", newMode.name, trusted ? 1 : 0)
        guard trusted else {
            problem = "Allow Notch Nook in Accessibility to switch modes"
            return
        }
        let previous = mode
        mode = newMode   // optimistic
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

/// Opens Control Center's Sound menu-bar panel, presses the named listening mode, closes it.
/// Blocking; call off the main thread.
enum ControlCenterSound {
    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func press(mode name: String) -> Bool {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier
        else { trace("Control Center process not found"); return false }
        let app = AXUIElementCreateApplication(pid)
        // The Sound icon used to belong to Control Center; on newer macOS the menu-bar extras can
        // live in another process, so check Control Center first, then every other running app.
        var sound: AXUIElement?
        var soundOwner = app
        var seen: [String] = []
        let others = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != pid }
        for candidate in [pid] + others.map(\.processIdentifier) {
            let owner = AXUIElementCreateApplication(candidate)
            AXUIElementSetMessagingTimeout(owner, 0.3)
            var items: [AXUIElement] = []
            if let extras: AXUIElement = attr(owner, "AXExtrasMenuBar") {
                // MenuBarAgent wraps each icon in an AXGroup; look inside the groups too.
                let top: [AXUIElement] = attr(extras, kAXChildrenAttribute) ?? []
                items = top.flatMap { [$0] + menuBarItems(in: $0, depth: 1) }
            }
            if candidate == pid && items.isEmpty { items = menuBarItems(in: owner, depth: 0) }
            if !items.isEmpty {
                let who = NSRunningApplication(processIdentifier: candidate)?.bundleIdentifier ?? "pid \(candidate)"
                seen.append(who + ": " + items.map(describe).joined(separator: " | "))
                if let extras: AXUIElement = attr(owner, "AXExtrasMenuBar") { seen.append(dump(extras, depth: 0, maxDepth: 4)) }
            }
            let isItem = { (e: AXUIElement) in (attr(e, kAXRoleAttribute) as String?) == "AXMenuBarItem" }
            if let hit = items.first(where: { isItem($0) && isSoundItem($0) }) ?? items.first(where: { isSoundItem($0) }) {
                sound = hit
                soundOwner = owner
                trace("Sound item is in %@", NSRunningApplication(processIdentifier: candidate)?.bundleIdentifier ?? "pid \(candidate)")
                break
            }
        }
        guard let sound else {
            trace("Sound item not found. Menu-bar extras seen:\n%@", seen.joined(separator: "\n"))
            return false
        }
        trace("found Sound item: %@", describe(sound))
        AXUIElementPerformAction(sound, kAXPressAction as CFString)
        defer { AXUIElementPerformAction(sound, kAXPressAction as CFString) }   // close the panel again

        // The panel takes a moment to appear and fill in.
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            let windows: [AXUIElement] = (attr(soundOwner, kAXWindowsAttribute) ?? [])
                + (soundOwner == app ? [] : attr(app, kAXWindowsAttribute) ?? [])
            for w in windows {
                if let target = find(name, in: w, depth: 0) {
                    let result = AXUIElementPerformAction(target, kAXPressAction as CFString)
                    trace("pressed %@ -> AXError %d. Panel: %@", describe(target), result.rawValue, dump(w, depth: 0))
                    return result == .success
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let windows: [AXUIElement] = (attr(soundOwner, kAXWindowsAttribute) ?? [])
            + (soundOwner == app ? [] : attr(app, kAXWindowsAttribute) ?? [])
        trace("'%@' not found in Sound panel: %@", name, windows.map { dump($0, depth: 0) }.joined(separator: "\n"))
        return false
    }

    /// Every AXMenuBarItem under `e`, a few levels deep.
    private static func menuBarItems(in e: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth < 5 else { return [] }
        let role: String = attr(e, kAXRoleAttribute) ?? ""
        if role == "AXMenuBarItem" { return [e] }
        let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) ?? []
        return kids.flatMap { menuBarItems(in: $0, depth: depth + 1) }
    }

    private static func isSoundItem(_ e: AXUIElement) -> Bool {
        let id: String = attr(e, "AXIdentifier") ?? ""
        let desc: String = attr(e, kAXDescriptionAttribute) ?? ""
        let title: String = attr(e, kAXTitleAttribute) ?? ""
        return id.localizedCaseInsensitiveContains("sound") || desc.localizedCaseInsensitiveContains("sound")
            || title.localizedCaseInsensitiveContains("sound") || desc.localizedCaseInsensitiveContains("volume")
    }

    private static func find(_ name: String, in e: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 14 else { return nil }
        let role: String = attr(e, kAXRoleAttribute) ?? ""
        if ["AXCheckBox", "AXButton", "AXRadioButton", "AXMenuItem"].contains(role),
           [attr(e, kAXTitleAttribute), attr(e, kAXDescriptionAttribute), attr(e, "AXIdentifier")]
               .compactMap({ $0 as String? }).contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame
                   || $0.localizedCaseInsensitiveContains(name.replacingOccurrences(of: " ", with: "")) }) {
            return e
        }
        let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) ?? []
        for k in kids { if let hit = find(name, in: k, depth: depth + 1) { return hit } }
        return nil
    }

    private static func attr<T>(_ e: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func describe(_ e: AXUIElement) -> String {
        let parts: [String?] = [attr(e, kAXRoleAttribute), attr(e, kAXTitleAttribute), attr(e, kAXDescriptionAttribute), attr(e, "AXIdentifier")]
        return parts.compactMap { $0 }.joined(separator: "/")
    }

    private static func dump(_ e: AXUIElement, depth: Int, maxDepth: Int = 10) -> String {
        guard depth < maxDepth else { return "" }
        let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) ?? []
        return String(repeating: "  ", count: depth) + describe(e) + "\n"
            + kids.map { dump($0, depth: depth + 1, maxDepth: maxDepth) }.joined()
    }
}

/// Appends a line to ~/Library/Logs/NotchNook.log (and the system log) for debugging AirPods switching.
func trace(_ format: String, _ args: CVarArg...) {
    let line = String(format: format, arguments: args)
    NSLog("NotchNook: %@", line)
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NotchNook.log")
    let data = Data("\(Date()) \(line)\n".utf8)
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
    else { try? data.write(to: url) }
}

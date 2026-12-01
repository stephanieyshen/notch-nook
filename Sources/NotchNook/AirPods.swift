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
            mode = Self.int(d, "listeningMode").flatMap(ListeningMode.init(rawValue:))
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
        NSLog("NotchNook: switch to %@ (accessibility trusted=%d)", newMode.name, trusted ? 1 : 0)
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
        else { NSLog("NotchNook: Control Center process not found"); return false }
        let app = AXUIElementCreateApplication(pid)
        var raw: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &raw)
        guard err == .success, let extras = raw.map({ $0 as! AXUIElement }) else {
            NSLog("NotchNook: no extras menu bar (AXError %d, trusted=%d)", err.rawValue, AXIsProcessTrusted() ? 1 : 0)
            return false
        }
        let items: [AXUIElement] = attr(extras, kAXChildrenAttribute) ?? []
        guard let sound = items.first(where: { isSoundItem($0) }) else {
            NSLog("NotchNook: Sound menu-bar item not found among %@", items.map(describe).joined(separator: " | "))
            return false
        }
        AXUIElementPerformAction(sound, kAXPressAction as CFString)
        defer { AXUIElementPerformAction(sound, kAXPressAction as CFString) }   // close the panel again

        // The panel takes a moment to appear and fill in.
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            let windows: [AXUIElement] = attr(app, kAXWindowsAttribute) ?? []
            for w in windows {
                if let target = find(name, in: w, depth: 0) {
                    let result = AXUIElementPerformAction(target, kAXPressAction as CFString)
                    NSLog("NotchNook: pressed %@ -> AXError %d. Panel: %@", describe(target), result.rawValue, dump(w, depth: 0))
                    return result == .success
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let windows: [AXUIElement] = attr(app, kAXWindowsAttribute) ?? []
        NSLog("NotchNook: '%@' not found in Sound panel: %@", name, windows.map { dump($0, depth: 0) }.joined(separator: "\n"))
        return false
    }

    private static func isSoundItem(_ e: AXUIElement) -> Bool {
        let id: String = attr(e, "AXIdentifier") ?? ""
        let desc: String = attr(e, kAXDescriptionAttribute) ?? ""
        return id == "com.apple.menuextra.sound" || desc.localizedCaseInsensitiveContains("sound")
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

    private static func dump(_ e: AXUIElement, depth: Int) -> String {
        guard depth < 10 else { return "" }
        let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) ?? []
        return String(repeating: "  ", count: depth) + describe(e) + "\n" + kids.map { dump($0, depth: depth + 1) }.joined()
    }
}

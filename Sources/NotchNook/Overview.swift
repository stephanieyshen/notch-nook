import AppKit
import SwiftUI
import ApplicationServices
import NotchNookCore

/// One window in the overview.
struct OverviewWindow: Identifiable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    let app: String
    let title: String?
    let frame: CGRect
    let spaceID: Int
}

/// One desktop (or full-screen app) and its windows, front to back.
struct OverviewSpace: Identifiable, Equatable {
    let id: Int
    /// Stable across restarts (the space's uuid), for its name and place in the overview.
    let key: String
    /// "Desktop 2", or the full-screen app's name.
    let usualName: String
    var name: String
    let isCurrent: Bool
    let windows: [OverviewWindow]
}

struct BrowserTab: Identifiable, Equatable {
    let index: Int          // 1-based, as AppleScript counts
    let title: String
    let url: String
    let isActive: Bool
    var id: Int { index }
    var host: String { URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "") ?? "" }
}

/// The three-finger-swipe overview: every desktop, its windows, and Chrome's tabs. Reading is
/// cheap and happens on show; Chrome is asked over AppleScript off the main thread.
@MainActor
final class Overview: ObservableObject {
    @Published private(set) var isShown = false
    @Published private(set) var spaces: [OverviewSpace] = []
    /// Chrome tabs by the window they're in.
    @Published private(set) var tabs: [CGWindowID: [BrowserTab]] = [:]
    @Published var expanded: Set<CGWindowID> = []
    @Published var hovered: String?
    private(set) var pokedAt: Date?

    /// Chrome's own window ids (for AppleScript), by on-screen window.
    private var chromeIDs: [CGWindowID: Int] = [:]
    /// Spaces in Mission Control order on the current display, for stepping with ⌃← / ⌃→.
    private var order: [Int] = []
    private var currentSpace = 0

    // MARK: Your names and order for desktops (the overview's own; macOS's order stays as it is), and moving windows.
    /// The desktop whose name is being edited.
    @Published var renaming: String?
    /// The card being dragged to a new place.
    @Published var dragging: String?
    /// The window row being dragged (onto another window to restack, onto a desktop to move it there).
    @Published var draggingWindow: OverviewWindow?
    /// The desktop a dragged window would land on, to light it up.
    @Published var windowDropSpace: Int?
    /// Restacking windows activates their apps (and may visit their desktop); the overview
    /// stays up through that instead of tucking away as it normally would.
    private(set) var rearranging = false
    /// The card under the pointer (shows its rename pencil).
    @Published var hoveredCard: String?
    private let defaults = UserDefaults.standard
    private var customNames: [String: String] {
        get { defaults.dictionary(forKey: "overview.names") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "overview.names") }
    }
    private var savedOrder: [String] {
        get { defaults.stringArray(forKey: "overview.order") ?? [] }
        set { defaults.set(newValue, forKey: "overview.order") }
    }
    /// Accessibility, needed to move windows for real.
    @Published private(set) var canControl = AXIsProcessTrusted()
    /// A short note when moving something didn't work.
    @Published var note: String?

    func askForControl() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        canControl = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    func rename(_ key: String, to typed: String) {
        renaming = nil
        guard let i = spaces.firstIndex(where: { $0.key == key }) else { return }
        let custom = DesktopArrangement.customName(typed, usual: spaces[i].usualName)
        customNames[key] = custom
        spaces[i].name = custom ?? spaces[i].usualName
    }

    /// While a card is dragged over another, it takes that one's place (in the overview only).
    func moveDragged(onto target: String) {
        guard let dragging else { return }
        let order = DesktopArrangement.move(dragging, onto: target, in: spaces.map(\.key))
        guard order != spaces.map(\.key) else { return }
        spaces.sort { (order.firstIndex(of: $0.key) ?? 0) < (order.firstIndex(of: $1.key) ?? 0) }
        savedOrder = order
    }

    /// A drag ended (dropped, or let go somewhere else).
    func finishDrags() {
        dragging = nil
        draggingWindow = nil
        windowDropSpace = nil
    }

    /// macOS's spaces with your names and order on them.
    private func named(_ read: [OverviewSpace]) -> [OverviewSpace] {
        let order = DesktopArrangement.arrange(read.map(\.key), saved: savedOrder)
        let names = customNames
        return order.compactMap { key in
            guard var space = read.first(where: { $0.key == key }) else { return nil }
            space.name = names[key] ?? space.usualName
            return space
        }
    }

    var onShowChange: ((Bool) -> Void)?

    var tabCount: Int { tabs.values.reduce(0) { $0 + $1.count } }
    var windowCount: Int { spaces.reduce(0) { $0 + $1.windows.count } }

    func poke() { pokedAt = Date() }

    // MARK: Search: type while the overview is up to filter windows and tabs; return jumps.

    @Published private(set) var query = "" { didSet { selected = 0 } }
    /// Index into `hits` that return opens (arrow keys move it).
    @Published private(set) var selected = 0

    /// Something a search can jump to: a window, or one tab in it.
    struct Hit {
        let window: OverviewWindow
        let tab: BrowserTab?
        var key: String { tab.map { "t\(window.id).\($0.index)" } ?? "w\(window.id)" }
    }

    private func windowMatches(_ w: OverviewWindow) -> Bool {
        SearchMatch.matches(query, in: [w.title ?? "", w.app])
    }

    /// Tabs to list under a window: all of them, or while searching, the matching ones
    /// (all of them when the window itself matches).
    func visibleTabs(for w: OverviewWindow) -> [BrowserTab] {
        let all = tabs[w.id] ?? []
        guard !query.isEmpty, !windowMatches(w) else { return all }
        return all.filter { SearchMatch.matches(query, in: [$0.title, $0.host]) }
    }

    /// Desktops with only the windows that match; desktops with none are left out.
    var visibleSpaces: [OverviewSpace] {
        guard !query.isEmpty else { return spaces }
        return spaces.compactMap { space in
            let windows = space.windows.filter { windowMatches($0) || !visibleTabs(for: $0).isEmpty }
            guard !windows.isEmpty else { return nil }
            return OverviewSpace(id: space.id, key: space.key, usualName: space.usualName, name: space.name,
                                 isCurrent: space.isCurrent, windows: windows)
        }
    }

    var hits: [Hit] {
        guard !query.isEmpty else { return [] }
        return visibleSpaces.flatMap(\.windows).flatMap { w -> [Hit] in
            let own = windowMatches(w) ? [Hit(window: w, tab: nil)] : []
            return own + (windowMatches(w) ? [] : visibleTabs(for: w).map { Hit(window: w, tab: $0) })
        }
    }

    /// The row return would open, to highlight it.
    var selectedKey: String? {
        let hits = hits
        return hits.indices.contains(selected) ? hits[selected].key : nil
    }

    /// Keys typed while the overview is up. Returns false for keys it leaves alone.
    func handleKey(_ event: NSEvent) -> Bool {
        if renaming != nil { return false }   // the name field takes the typing
        if !event.modifierFlags.intersection([.command, .control]).isEmpty { return false }
        switch event.keyCode {
        case 53:   // esc: clear the search first, then tuck away
            if query.isEmpty { hide() } else { query = "" }
        case 36, 76:   // return
            let hits = hits
            if hits.indices.contains(selected) { focus(hits[selected].window, tab: hits[selected].tab) }
        case 125: selected = min(selected + 1, max(0, hits.count - 1))   // ↓
        case 126: selected = max(selected - 1, 0)   // ↑
        case 51: if !query.isEmpty { query.removeLast() }   // delete
        default:
            guard let chars = event.characters, !chars.isEmpty,
                  chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 })
            else { return false }
            query += chars
        }
        return true
    }

    func toggle() { isShown ? hide() : show() }

    func show() {
        refresh()
        UserDefaults.standard.removeObject(forKey: "overview.order")   // the old overview-only order
        trace("overview: accessibility %@", canControl ? "on" : "off")
        isShown = true
        onShowChange?(true)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        renaming = nil
        note = nil
        dragging = nil
        draggingWindow = nil
        windowDropSpace = nil
        hovered = nil
        query = ""
        onShowChange?(false)
    }

    // MARK: Reading

    func refresh() {
        let read = SpaceReader.read()
        spaces = named(read.spaces)
        canControl = AXIsProcessTrusted()
        order = read.order
        currentSpace = read.current
        fetchTabs()
    }

    private func fetchTabs() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: ChromeScript.bundleID).first != nil else {
            tabs = [:]
            chromeIDs = [:]
            return
        }
        SpotifyScript.queue.async {
            let windows = ChromeScript.windows()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.apply(windows) }
            }
        }
    }

    private func apply(_ browser: [ChromeScript.Window]?) {
        guard let browser else { return }   // AppleScript failed (e.g. not allowed yet): leave windows as they are
        let chromeWindows = spaces.flatMap(\.windows).filter { $0.app == "Google Chrome" }
        let matches = Desktops.match(
            browser: browser.map { ($0.frame, $0.title) },
            screen: chromeWindows.map { ([Int($0.frame.minX), Int($0.frame.minY), Int($0.frame.width), Int($0.frame.height)], $0.title) })
        var tabs: [CGWindowID: [BrowserTab]] = [:]
        var ids: [CGWindowID: Int] = [:]
        for (b, m) in zip(browser, matches) {
            guard let m else { trace("overview: no window for chrome %@ %@", b.title, b.frame.description); continue }
            tabs[chromeWindows[m].id] = b.tabs
            ids[chromeWindows[m].id] = b.id
        }
        // Chrome's other on-screen windows (popups, bubbles) aren't windows you'd go back to.
        let keep = Set(ids.keys)
        spaces = spaces.map { s in
            OverviewSpace(id: s.id, key: s.key, usualName: s.usualName, name: s.name, isCurrent: s.isCurrent,
                          windows: s.windows.filter { $0.app != "Google Chrome" || keep.contains($0.id) })
        }
        self.tabs = tabs
        chromeIDs = ids
    }

    // MARK: Going places

    func go(to space: OverviewSpace) {
        hide()
        let steps = Desktops.steps(from: currentSpace, to: space.id, in: order) ?? 0
        WindowFocus.queue.async { WindowFocus.switchSpace(steps: steps) }
    }

    func focus(_ window: OverviewWindow, tab: BrowserTab? = nil) {
        hide()
        let steps = Desktops.steps(from: currentSpace, to: window.spaceID, in: order) ?? 0
        let chromeID = chromeIDs[window.id]
        WindowFocus.queue.async {
            if let tab, let chromeID {
                SpotifyScript.queue.sync { ChromeScript.select(tab: tab.index, window: chromeID) }
            }
            WindowFocus.switchSpace(steps: steps)
            if steps != 0 { usleep(UInt32(300_000 + abs(steps) * 150_000)) }   // let the slide finish
            let raised = WindowFocus.raise(window: window.id, pid: window.pid)
            DispatchQueue.main.async {
                NSRunningApplication(processIdentifier: window.pid)?.activate()
                trace("overview: focused %@ (%d spaces over, raised %@)", window.app, steps, raised ? "yes" : "no")
            }
        }
    }

    /// Dropped onto another window on the same desktop: it takes that window's place in the
    /// stack. The windows are raised one by one (visiting that desktop if it isn't this one).
    func restack(_ moved: OverviewWindow, onto target: OverviewWindow) {
        guard canControl else { note = "allow accessibility to move windows"; return }
        guard moved.spaceID == target.spaceID, let s = spaces.firstIndex(where: { $0.id == moved.spaceID }),
              let plan = WindowLayering.plan(moving: moved.id, onto: target.id, in: spaces[s].windows.map(\.id))
        else { return }
        let byID = Dictionary(uniqueKeysWithValues: spaces[s].windows.map { ($0.id, $0) })
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            spaces[s] = OverviewSpace(id: spaces[s].id, key: spaces[s].key, usualName: spaces[s].usualName, name: spaces[s].name,
                                      isCurrent: spaces[s].isCurrent, windows: plan.order.compactMap { byID[$0] })
        }
        let raises = plan.raises.compactMap { byID[$0] }.map { ($0.id, $0.pid) }
        let away = Desktops.steps(from: currentSpace, to: moved.spaceID, in: order) ?? 0
        rearranging = true
        WindowFocus.queue.async {
            WindowFocus.switchSpace(steps: away)
            if away != 0 { usleep(UInt32(300_000 + abs(away) * 150_000)) }
            for (id, pid) in raises { WindowFocus.bringForward(window: id, pid: pid) }
            WindowFocus.switchSpace(steps: -away)
            if away != 0 { usleep(UInt32(300_000 + abs(away) * 150_000)) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    trace("overview: restacked %d window(s)", raises.count)
                    self.rearranging = false
                    // Raising activated other apps; take the keyboard back for search and esc.
                    if self.isShown { self.refresh(); self.onShowChange?(true) }
                }
            }
        }
    }

    /// Dropped onto another desktop: carries the window there. macOS won't let apps move other
    /// apps' windows directly any more, so this holds the window by its title bar and presses
    /// ⌃← / ⌃→, the way you'd drag it across by hand. The overview tucks away meanwhile.
    func carry(_ window: OverviewWindow, to space: OverviewSpace) {
        guard canControl else { note = "allow accessibility to move windows"; return }
        guard window.spaceID != space.id,
              let toWindow = Desktops.steps(from: currentSpace, to: window.spaceID, in: order),
              let across = Desktops.steps(from: window.spaceID, to: space.id, in: order) else { return }
        hide()
        WindowFocus.queue.async {
            defer { DispatchQueue.main.async { MainActor.assumeIsolated { self.show() } } }
            WindowFocus.switchSpace(steps: toWindow)
            if toWindow != 0 { usleep(UInt32(400_000 + abs(toWindow) * 200_000)) }
            let carried = WindowFocus.carry(window: window.id, pid: window.pid, steps: across)
            trace("overview: carried %@ %d desktop(s) over: %@", window.app, across, carried ? "yes" : "no grip")
            if !carried { DispatchQueue.main.async { MainActor.assumeIsolated { self.note = "couldn't get hold of that window" } } }
        }
    }

    func close(_ tab: BrowserTab, in window: OverviewWindow) {
        guard let chromeID = chromeIDs[window.id] else { return }
        // Drop it right away; Chrome's numbering shifts, so re-read afterwards.
        tabs[window.id]?.removeAll { $0.index == tab.index }
        SpotifyScript.queue.async {
            ChromeScript.close(tab: tab.index, window: chromeID)
            let windows = ChromeScript.windows()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.apply(windows) } }
        }
    }
}

/// Spaces and windows from the window server (private CGS calls, the ones Mission Control's
/// helpers use). No window titles, so no Screen Recording permission is needed.
enum SpaceReader {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let handle = dlopen(nil, RTLD_NOW)
    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
    }

    /// Apps whose windows are part of the system rather than things you work in.
    private static let skip: Set<String> = ["Window Server", "Dock", "Control Center", "Notification Center",
                                             "Spotlight", "AutoFill", "Open and Save Panel Service",
                                             "QuickLookUIService", "Wallpaper", "Notch Nook", "NotchNook"]

    static func read() -> (spaces: [OverviewSpace], order: [Int], current: Int) {
        guard let connection = symbol("CGSMainConnectionID", MainConnection.self)?(),
              let displays = symbol("CGSCopyManagedDisplaySpaces", CopyDisplaySpaces.self)?(connection)?
                .takeRetainedValue() as? [[String: Any]],
              let spacesFor = symbol("CGSCopySpacesForWindows", CopySpacesForWindows.self) else {
            trace("overview: can't read spaces")
            return ([], [], 0)
        }
        // The display under the pointer (where ⌃← / ⌃→ act); the first if that can't be told.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let uuid = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .flatMap { CGDisplayCreateUUIDFromDisplayID($0.uint32Value)?.takeRetainedValue() }
            .map { CFUUIDCreateString(nil, $0) as String }
        let display = displays.first { ($0["Display Identifier"] as? String) == uuid } ?? displays.first ?? [:]

        let current = ((display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int) ?? 0
        let raw = (display["Spaces"] as? [[String: Any]]) ?? []
        let spaces: [Desktops.Space] = raw.compactMap { s in
            guard let id = s["ManagedSpaceID"] as? Int else { return nil }
            return Desktops.Space(id: id, isFullScreen: (s["type"] as? Int) == 4)
        }
        var keys: [Int: String] = [:]
        for s in raw {
            if let id = s["ManagedSpaceID"] as? Int { keys[id] = (s["uuid"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "id\(id)" }
        }

        let mine = ProcessInfo.processInfo.processIdentifier
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var bySpace: [Int: [OverviewWindow]] = [:]
        for w in info {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != mine,
                  let app = w[kCGWindowOwnerName as String] as? String, !skip.contains(app),
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict),
                  frame.width >= 120, frame.height >= 120 else { continue }
            // Windows on exactly one space; minimised and all-desktops windows are left out.
            let on = spacesFor(connection, 7, [id] as CFArray)?.takeRetainedValue() as? [Int] ?? []
            guard on.count == 1, let space = on.first else { continue }
            // Titles aren't read: that would need Screen Recording. Windows show by app (Chrome by its tabs).
            bySpace[space, default: []].append(
                OverviewWindow(id: CGWindowID(id), pid: pid, app: app, title: nil, frame: frame, spaceID: space))
        }

        let names = Desktops.names(for: spaces) { id in
            let apps = (bySpace[id] ?? []).map(\.app).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return apps.isEmpty ? nil : apps.joined(separator: " & ")
        }
        let result = zip(spaces, names).map { s, name in
            OverviewSpace(id: s.id, key: keys[s.id] ?? "id\(s.id)", usualName: name, name: name,
                          isCurrent: s.id == current, windows: bySpace[s.id] ?? [])
        }
        return (result, spaces.map(\.id), current)
    }
}

/// Moving between spaces and raising windows. Uses Accessibility (already granted for AirPods)
/// and runs off the main thread, since a busy app can stall AX calls.
enum WindowFocus {
    static let queue = DispatchQueue(label: "NotchNook.overview", qos: .userInitiated)

    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow = dlsym(dlopen(nil, RTLD_NOW), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetWindow.self) }

    /// Presses ⌃→ or ⌃← (Mission Control's "move a space" shortcuts) the given number of times.
    static func switchSpace(steps: Int) {
        guard steps != 0 else { return }
        let key: CGKeyCode = steps > 0 ? 124 : 123
        for _ in 0..<abs(steps) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
                event?.flags = [.maskControl, .maskSecondaryFn]
                event?.post(tap: .cghidEventTap)
            }
            usleep(60_000)
        }
    }

    /// Brings one window to the front of its app. False if it couldn't be found.
    static func raise(window id: CGWindowID, pid: pid_t) -> Bool {
        guard let w = element(window: id, pid: pid) else { return false }
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        return true
    }

    private static func element(window id: CGWindowID, pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard let getWindow, AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        return windows.first { w in
            var wid: CGWindowID = 0
            return getWindow(w, &wid) == .success && wid == id
        }
    }

    /// Raises a window above everything else on its desktop: its own app's windows (AX), then
    /// other apps' (activating the app brings just its main window forward).
    static func bringForward(window id: CGWindowID, pid: pid_t) {
        guard raise(window: id, pid: pid) else { return }
        DispatchQueue.main.sync { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
        usleep(150_000)
    }

    /// Holds the window by its title bar (just right of the green button, which is empty bar in
    /// nearly every app), presses ⌃←/⌃→ `steps` times so it travels along, then lets go and puts
    /// the pointer back.
    static func carry(window id: CGWindowID, pid: pid_t, steps: Int) -> Bool {
        guard steps != 0 else { return false }
        // Apps only list windows on the desktop that's showing, so wait for the switch to settle.
        var found: AXUIElement?
        for _ in 0..<25 {
            found = element(window: id, pid: pid)
            if found != nil { break }
            usleep(100_000)
        }
        guard let w = found else { return false }
        usleep(150_000)
        bringForward(window: id, pid: pid)
        guard let grip = grip(of: w) else { return false }
        let back = CGEvent(source: nil)?.location ?? grip
        func mouse(_ type: CGEventType, _ at: CGPoint) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
        }
        mouse(.mouseMoved, grip)
        usleep(50_000)
        mouse(.leftMouseDown, grip)
        usleep(120_000)
        mouse(.leftMouseDragged, CGPoint(x: grip.x + 1, y: grip.y))
        usleep(120_000)
        switchSpace(steps: steps)
        usleep(UInt32(450_000 + abs(steps) * 250_000))
        mouse(.leftMouseUp, CGPoint(x: grip.x + 1, y: grip.y))
        usleep(50_000)
        mouse(.mouseMoved, back)
        return true
    }

    /// A point on the window's title bar to hold it by (screen coordinates, top-left origin).
    private static func grip(of w: AXUIElement) -> CGPoint? {
        func rect(_ element: AXUIElement) -> CGRect? {
            var p: CFTypeRef?, s: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &p) == .success,
                  AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &s) == .success else { return nil }
            var origin = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(p as! AXValue, .cgPoint, &origin)
            AXValueGetValue(s as! AXValue, .cgSize, &size)
            return CGRect(origin: origin, size: size)
        }
        var zoom: CFTypeRef?
        if AXUIElementCopyAttributeValue(w, kAXZoomButtonAttribute as CFString, &zoom) == .success,
           let button = zoom, CFGetTypeID(button) == AXUIElementGetTypeID(), let z = rect(button as! AXUIElement) {
            return CGPoint(x: z.maxX + 6, y: z.midY)
        }
        guard let frame = rect(w) else { return nil }
        return CGPoint(x: frame.minX + 80, y: frame.minY + 10)
    }
}

/// Chrome over AppleScript. Run only on `SpotifyScript.queue` (NSAppleScript isn't thread-safe),
/// and only when Chrome is already running, so it's never launched by asking.
enum ChromeScript {
    static let bundleID = "com.google.Chrome"

    struct Window {
        let id: Int
        let frame: [Int]      // x, y, width, height, top-left origin like the window server's
        let title: String
        let tabs: [BrowserTab]
    }

    private static let source = """
    tell application id "com.google.Chrome"
        set out to {}
        repeat with w in windows
            set b to bounds of w
            set end of out to {id of w, b, title of w, active tab index of w, title of tabs of w, URL of tabs of w}
        end repeat
        return out
    end tell
    """
    nonisolated(unsafe) private static var script = NSAppleScript(source: source)

    /// Nil if Chrome couldn't be asked (not running, or not allowed yet).
    static func windows() -> [Window]? {
        var error: NSDictionary?
        guard let list = script?.executeAndReturnError(&error), error == nil else {
            trace("overview: chrome script failed: %@", (error?[NSAppleScript.errorMessage] as? String) ?? "?")
            return nil
        }
        return (0..<list.numberOfItems).compactMap { i -> Window? in
            guard let w = list.atIndex(i + 1), w.numberOfItems == 6,
                  let b = w.atIndex(2), b.numberOfItems == 4 else { return nil }
            let edges = (1...4).map { Int(b.atIndex($0)?.int32Value ?? 0) }
            let active = Int(w.atIndex(4)?.int32Value ?? 0)
            let titles = w.atIndex(5), urls = w.atIndex(6)
            let count = titles?.numberOfItems ?? 0
            let tabs = (0..<count).map { t in
                BrowserTab(index: t + 1,
                           title: titles?.atIndex(t + 1)?.stringValue ?? "",
                           url: urls?.atIndex(t + 1)?.stringValue ?? "",
                           isActive: t + 1 == active)
            }
            return Window(id: Int(w.atIndex(1)?.int32Value ?? 0),
                          frame: [edges[0], edges[1], edges[2] - edges[0], edges[3] - edges[1]],
                          title: w.atIndex(3)?.stringValue ?? "", tabs: tabs)
        }
    }

    static func select(tab: Int, window: Int) {
        run("tell application id \"\(bundleID)\" to set active tab index of (window id \(window)) to \(tab)")
    }

    static func close(tab: Int, window: Int) {
        run("tell application id \"\(bundleID)\" to close tab \(tab) of (window id \(window))")
    }

    private static func run(_ source: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { trace("overview: chrome: %@", (error[NSAppleScript.errorMessage] as? String) ?? "?") }
    }
}


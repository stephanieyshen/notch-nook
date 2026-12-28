import AppKit
import Combine
import SwiftUI
import NotchNookCore

/// Shared UI state for the drawer.
@MainActor
final class DrawerModel: ObservableObject {
    @Published var isOpen = false
    @Published var notchSize = NotchGeometry.fallbackNotchSize
    /// True on Macs with a real camera notch. Without one we draw a small pill instead.
    @Published var hasHardwareNotch = false

    @Published var tab = Tab.music
    /// Files are being dragged over the drawer.
    @Published var dropTargeted = false

    enum Tab: CaseIterable {
        case music, claude, lyrics, timer, clips, shelf, mirror
        var symbol: String {
            switch self {
            case .music: "music.note"; case .claude: "sparkle"; case .lyrics: "quote.bubble"; case .timer: "hourglass"; case .clips: "doc.on.clipboard"
            case .shelf: "tray.full"; case .mirror: "person.crop.square"
            }
        }
        var title: String {
            switch self {
            case .music: "Now playing"; case .claude: "Claude sessions"; case .lyrics: "Lyrics"; case .timer: "Timer"; case .clips: "Clipboard"; case .shelf: "Shelf"; case .mirror: "Mirror"
            }
        }
    }

    static let openWidth: CGFloat = 520
    /// Height of the drawer below the notch.
    static let contentHeight: CGFloat = 112
    /// The mirror gets a taller drawer so there's a face-sized picture.
    static let mirrorHeight: CGFloat = 250
    /// Width of each "ear" beside the closed notch while a timer runs.
    static let earWidth: CGFloat = 74

    /// Room for five sessions without scrolling.
    static let claudeHeight: CGFloat = 124

    static func contentHeight(for tab: Tab) -> CGFloat {
        tab == .mirror ? mirrorHeight : tab == .claude ? claudeHeight : contentHeight
    }
}

/// The drawer's SwiftUI host, also the drop target for files dragged onto the drawer.
/// Done in AppKit because SwiftUI's onDrop only takes file URLs; this also takes promised
/// files and raw images.
final class DropHostingView<Content: View>: NSHostingView<Content> {
    var onDragChange: (@MainActor (Bool) -> Void)?
    var onDrop: (@MainActor (NSPasteboard) -> Bool)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL, .URL, .png, .tiff]
            + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    }

    @MainActor required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        trace("shelf: drag entered (types: %@)", (sender.draggingPasteboard.types ?? []).map(\.rawValue).joined(separator: ", "))
        onDragChange?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: NSDraggingInfo?) { onDragChange?(false) }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragChange?(false)
        return onDrop?(sender.draggingPasteboard) ?? false
    }
}

/// Borderless panel that sits over the menu bar and never activates the app.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // No system "bonk" for keys nothing handles (e.g. typing after the timer field loses focus).
    override func noResponder(for eventSelector: Selector) {}

    // Keep AppKit from nudging the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the panel and decides when the drawer opens and closes.
///
/// Open: pointer enters the notch. Close: pointer leaves the drawer (after a short
/// grace period), or a swipe up on the trackpad. While closed the panel ignores the
/// mouse, so clicks pass through to the menu bar.
@MainActor
final class NotchController {
    let drawer = DrawerModel()
    let player = SpotifyPlayer()
    let pet = Pet()
    let airPods = AirPodsControl()
    let claude = ClaudeWatcher()
    let timer = FocusTimer()
    let mirror = CameraMirror()
    let shelf = ShelfModel()
    let overview = Overview()
    let battery = MacBattery()
    let clipboard = ClipboardHistory()
    let videoSpeed = VideoSpeed()
    let lyrics = LyricsModel()
    private let overviewPanel = OverviewPanel()
    private var dragPoll: Timer?
    private var frontWindowTimer: Timer?
    /// The drag pasteboard's count when no button was held; a change means a drag started.
    private var idleDragCount = NSPasteboard(name: .drag).changeCount
    private var subscriptions: Set<AnyCancellable> = []

    private let panel = NotchPanel()
    private var notchRect: CGRect = .zero
    private var monitors: [Any] = []
    private var closeTimer: Timer?
    private var swipe = SwipeUpDetector()
    /// After a swipe-close, don't reopen until the pointer has left the notch.
    private var suppressUntilExit = false

    func start() {
        let root = NotchView(drawer: drawer, player: player, pet: pet, airPods: airPods, claude: claude,
                             timer: timer, mirror: mirror, shelf: shelf, battery: battery, clipboard: clipboard, videoSpeed: videoSpeed, lyrics: lyrics,
                             jump: { [overview] window in overview.jump(to: window) })
        let host = DropHostingView(rootView: root)
        host.onDragChange = { [weak self] inside in
            guard let self else { return }
            self.drawer.dropTargeted = inside
            if inside && self.drawer.tab != .shelf {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { self.drawer.tab = .shelf }
            }
        }
        host.onDrop = { [weak self] pasteboard in
            self?.shelf.take(from: pasteboard, source: "drop") ?? false
        }
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()
        installMonitors()
        player.start()
        claude.readSpaces = { [overview] in overview.readSpaces() }
        claude.start()
        airPods.refresh()
        shelf.startWatching()
        startOverview()
        clipboard.start()

        // Global mouse monitors don't see drags from other apps, so poll while a button is held:
        // a file dragged onto the notch opens the drawer on the shelf so it can be dropped there.
        dragPoll = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForDrag() }
        }

        // The camera runs only while the mirror is on screen; the panel grows for the mirror tab.
        drawer.$isOpen.combineLatest(drawer.$tab)
            .sink { [weak self] open, tab in
                MainActor.assumeIsolated {
                    self?.mirror.setActive(open && tab == .mirror)
                    self?.fitPanel(to: tab)
                    // So ⌘V reaches the shelf without clicking it first; handed back on close.
                    if open && tab == .shelf { self?.panel.makeKey() }
                }
            }
            .store(in: &subscriptions)
        // Lyrics are looked up only while their tab is open, once per song.
        drawer.$isOpen.combineLatest(drawer.$tab, player.$snapshot.map { $0?.track })
            .sink { [weak self] open, tab, track in
                MainActor.assumeIsolated {
                    if open && tab == .lyrics { self?.lyrics.load(for: track) }
                }
            }
            .store(in: &subscriptions)
        battery.$percent.combineLatest(battery.$charging)
            .sink { [weak self] percent, charging in
                MainActor.assumeIsolated { self?.pet.sleepy = Battery.isLow(percent: percent, charging: charging) }
            }
            .store(in: &subscriptions)
    }

    // MARK: - Overview

    /// A three-finger swipe down shows every desktop; another (or esc, or a click) tucks it away.
    /// Down, because three fingers up is Mission Control; App Exposé (down) is off by default.
    private func startOverview() {
        overviewPanel.contentView = NSHostingView(rootView: OverviewView(overview: overview, timer: timer, claude: claude))
        overview.onShowChange = { [weak self] shown in self?.overviewShown(shown) }
        Multitouch.start { [weak self] direction in
            if direction == .down { self?.overview.toggle() }
        }
        // Which window you're in, noted now and then, so the overview can show the unused ones.
        frontWindowTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.overview.noteFrontWindow() }
        }
        // Moving to another space or app some other way puts it away too.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, self.overview.isShown else { return }
                    let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName
                    trace("overview: hidden by %@%@", name == NSWorkspace.activeSpaceDidChangeNotification ? "space change" : "app activation",
                          app.map { " (\($0))" } ?? "")
                    self.overview.hide()
                }
            }
        }
    }

    private func overviewShown(_ shown: Bool) {
        if shown {
            setOpen(false)
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            if let screen { overviewPanel.setFrame(screen.frame, display: true) }
            overviewPanel.orderFrontRegardless()
            overviewPanel.makeKey()   // for esc
            trace("overview: %d spaces, %d windows: %@", overview.spaces.count, overview.windowCount,
                  overview.spaces.map { "\($0.name)[\($0.windows.map { $0.title ?? $0.app }.joined(separator: ", "))]" }.joined(separator: " "))
        } else {
            // Let it fade out first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, !self.overview.isShown else { return }
                self.overviewPanel.orderOut(nil)
            }
        }
    }

    private var panelHeight: CGFloat = 0
    private var shrinkWork: DispatchWorkItem?

    /// Grow the panel right away; shrink it after the drawer's animation has finished.
    private func fitPanel(to tab: DrawerModel.Tab) {
        let needed = notchRect.height + DrawerModel.contentHeight(for: tab)
        shrinkWork?.cancel()
        if needed >= panelHeight {
            setPanelHeight(needed)
        } else {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.setPanelHeight(needed) }
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    private func setPanelHeight(_ height: CGFloat) {
        guard let screen = Self.notchScreen() else { return }
        panelHeight = height
        let size = CGSize(width: DrawerModel.openWidth, height: height)
        panel.setFrame(NotchGeometry.drawerFrame(notch: notchRect, screenFrame: screen.frame, size: size), display: true)
    }

    /// Recompute the notch and move the panel. Call when screens change.
    func reposition() {
        guard let screen = Self.notchScreen() else { return }
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        notchRect = NotchGeometry.notchRect(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            leftArea: screen.auxiliaryTopLeftArea,
            rightArea: screen.auxiliaryTopRightArea,
            menuBarHeight: menuBarHeight
        )
        drawer.notchSize = notchRect.size
        drawer.hasHardwareNotch = screen.safeAreaInsets.top > 0

        setPanelHeight(notchRect.height + DrawerModel.contentHeight(for: drawer.tab))
    }

    /// The built-in display with a notch, or the main display.
    private static func notchScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    // MARK: - Mouse handling

    private func installMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        // Global: pointer over other apps (and over our panel while it ignores the mouse).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) { monitors.append(m) }
        // Local: pointer over our own panel while it is open.
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self else { return event }
            // While the overview is up, keys search it (esc clears, then tucks it away).
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard self.overview.isShown else { return false }
                return self.overview.handleKey(event)
            }
            return handled ? nil : event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v"
            else { return event }
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard self.drawer.isOpen, self.drawer.tab == .shelf else { return false }
                self.shelf.take(from: .general, source: "⌘V")
                return true
            }
            return handled ? nil : event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event) }
            return event
        }) { monitors.append(m) }
    }

    private func pointerMoved() {
        let p = NSEvent.mouseLocation
        // A little slack around the notch so it's easy to hit; open drawer uses its whole panel.
        let hotZone = drawer.isOpen ? panel.frame : closedZone
        if hotZone.contains(p) {
            closeTimer?.invalidate()
            closeTimer = nil
            if !drawer.isOpen && !suppressUntilExit { setOpen(true) }
        } else {
            if !closedZone.contains(p) { suppressUntilExit = false }
            if drawer.isOpen && closeTimer == nil {
                closeTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.closeTimer = nil
                        // Mid-drag (e.g. pulling a file off the shelf): wait until it's let go.
                        if NSEvent.pressedMouseButtons & 1 != 0 { self?.pointerMoved(); return }
                        self?.setOpen(false)
                    }
                }
            }
        }
    }

    private func checkForDrag() {
        let pasteboard = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 != 0 else { idleDragCount = pasteboard.changeCount; return }
        // A generous zone below the notch, so the drawer opens before the drag reaches the top
        // edge of the screen (which would open Mission Control instead).
        let dragZone = CGRect(x: notchRect.midX - notchRect.width / 2 - 150, y: notchRect.minY - 140,
                              width: notchRect.width + 300, height: notchRect.height + 140)
        guard pasteboard.changeCount != idleDragCount, !drawer.isOpen,
              dragZone.contains(NSEvent.mouseLocation) else { return }
        trace("shelf: drag near the notch, opening")
        drawer.tab = .shelf
        setOpen(true)
    }

    /// The closed notch plus a little slack, and the timer's ears when they're showing.
    private var closedZone: CGRect {
        notchRect.insetBy(dx: timer.isActive ? -DrawerModel.earWidth - 8 : -10, dy: -6)
    }

    private func scrolled(_ event: NSEvent) {
        guard drawer.isOpen else { return }
        let swipedUp = swipe.feed(
            deltaY: event.scrollingDeltaY,
            directionInverted: event.isDirectionInvertedFromDevice,
            began: event.phase.contains(.began),
            isMomentum: !event.momentumPhase.isEmpty
        )
        if swipedUp {
            suppressUntilExit = true
            setOpen(false)
        }
    }

    private func setOpen(_ open: Bool) {
        guard drawer.isOpen != open else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            drawer.isOpen = open
        }
        panel.ignoresMouseEvents = !open
        if open {
            if timer.isRinging { drawer.tab = .timer }
            player.refreshNow()
            airPods.refresh()
        } else if panel.isKeyWindow {
            // Typing went to the timer field; hand the keyboard back to the app you were in.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }
}

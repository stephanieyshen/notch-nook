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

    enum Tab: CaseIterable {
        case music, timer, mirror
        var symbol: String {
            switch self { case .music: "music.note"; case .timer: "hourglass"; case .mirror: "person.crop.square" }
        }
        var title: String {
            switch self { case .music: "Now playing"; case .timer: "Timer"; case .mirror: "Mirror" }
        }
    }

    static let openWidth: CGFloat = 460
    /// Height of the drawer below the notch.
    static let contentHeight: CGFloat = 112
    /// The mirror gets a taller drawer so there's a face-sized picture.
    static let mirrorHeight: CGFloat = 250
    /// Width of each "ear" beside the closed notch while a timer runs.
    static let earWidth: CGFloat = 74

    static func contentHeight(for tab: Tab) -> CGFloat { tab == .mirror ? mirrorHeight : contentHeight }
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
    let waiting = WaitingWatcher()
    let timer = FocusTimer()
    let mirror = CameraMirror()
    private var subscriptions: Set<AnyCancellable> = []

    private let panel = NotchPanel()
    private var notchRect: CGRect = .zero
    private var monitors: [Any] = []
    private var closeTimer: Timer?
    private var swipe = SwipeUpDetector()
    /// After a swipe-close, don't reopen until the pointer has left the notch.
    private var suppressUntilExit = false

    func start() {
        let root = NotchView(drawer: drawer, player: player, pet: pet, airPods: airPods, waiting: waiting,
                             timer: timer, mirror: mirror)
        panel.contentView = NSHostingView(rootView: root)
        reposition()
        panel.orderFrontRegardless()
        installMonitors()
        player.start()
        waiting.start()
        airPods.refresh()

        // The camera runs only while the mirror is on screen; the panel grows for the mirror tab.
        drawer.$isOpen.combineLatest(drawer.$tab)
            .sink { [weak self] open, tab in
                MainActor.assumeIsolated {
                    self?.mirror.setActive(open && tab == .mirror)
                    self?.fitPanel(to: tab)
                }
            }
            .store(in: &subscriptions)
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
                        self?.setOpen(false)
                    }
                }
            }
        }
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

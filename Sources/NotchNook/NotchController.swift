import AppKit
import SwiftUI
import NotchNookCore

/// Shared UI state for the drawer.
@MainActor
final class DrawerModel: ObservableObject {
    @Published var isOpen = false
    @Published var notchSize = NotchGeometry.fallbackNotchSize
    /// True on Macs with a real camera notch. Without one we draw a small pill instead.
    @Published var hasHardwareNotch = false

    static let openWidth: CGFloat = 680
    /// Height of the drawer below the notch.
    static let contentHeight: CGFloat = 236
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
    let weather = WeatherService()
    lazy var nook = NookModel(player: player, weather: weather)

    private let panel = NotchPanel()
    private var notchRect: CGRect = .zero
    private var monitors: [Any] = []
    private var closeTimer: Timer?
    private var swipe = SwipeUpDetector()
    /// After a swipe-close, don't reopen until the pointer has left the notch.
    private var suppressUntilExit = false

    func start() {
        let root = NotchView(drawer: drawer, player: player, nook: nook)
        panel.contentView = NSHostingView(rootView: root)
        nook.onNoteEditingEnded = { [weak self] in self?.releaseKeyboard() }
        reposition()
        panel.orderFrontRegardless()
        installMonitors()
        player.start()
        weather.start()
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

        let size = CGSize(width: DrawerModel.openWidth, height: notchRect.height + DrawerModel.contentHeight)
        panel.setFrame(
            NotchGeometry.drawerFrame(notch: notchRect, screenFrame: screen.frame, size: size),
            display: true
        )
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
        let hotZone = drawer.isOpen ? panel.frame : notchRect.insetBy(dx: -10, dy: -6)
        if hotZone.contains(p) {
            closeTimer?.invalidate()
            closeTimer = nil
            if !drawer.isOpen && !suppressUntilExit { setOpen(true) }
        } else {
            if !notchRect.insetBy(dx: -10, dy: -6).contains(p) { suppressUntilExit = false }
            // Stay open while typing a note, even if the pointer wanders off.
            if drawer.isOpen && closeTimer == nil && !nook.isEditingNote {
                closeTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.closeTimer = nil
                        self?.setOpen(false)
                    }
                }
            }
        }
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
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            drawer.isOpen = open
        }
        panel.ignoresMouseEvents = !open
        if open {
            player.refreshNow()
            weather.refreshIfStale()
            nook.refreshDay()
        } else {
            nook.commitNote()
            releaseKeyboard()
        }
    }

    /// The note field makes the panel key so you can type. Hand the keyboard back to
    /// whatever app you were in: ordering the panel out passes key focus on.
    private func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }
}

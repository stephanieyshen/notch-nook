import AppKit
import SwiftUI
import NotchNookCore

/// A full-screen, see-through panel for the overview. Floats over every space and full-screen app.
final class OverviewPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override func noResponder(for eventSelector: Selector) {}
}

/// Frosted glass behind the overview.
struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct OverviewView: View {
    @ObservedObject var overview: Overview
    @ObservedObject var timer: FocusTimer
    @ObservedObject var waiting: WaitingWatcher

    var body: some View {
        ZStack {
            // Click anywhere empty to tuck it away.
            backdrop
                .contentShape(Rectangle())
                .onTapGesture { overview.hide() }
                .onDrop(of: [.plainText], isTargeted: nil) { _ in overview.finishDrags(); return true }
            VStack(alignment: .leading, spacing: 26) {
                header
                if overview.spaces.isEmpty {
                    Text("couldn't see your desktops")
                        .font(Storybook.font(16).italic())
                        .foregroundStyle(.white.opacity(0.6))
                } else if overview.visibleSpaces.isEmpty {
                    Text("nothing matches “\(overview.query)”")
                        .font(Storybook.font(16).italic())
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    cards
                }
                footer
            }
            .padding(.horizontal, 56)
            .padding(.top, 70)
            .padding(.bottom, 40)
        }
        .opacity(overview.isShown ? 1 : 0)
        .scaleEffect(overview.isShown ? 1 : 1.03)
        .animation(.easeOut(duration: 0.22), value: overview.isShown)
    }

    private var backdrop: some View {
        ZStack {
            Frost().opacity(0.82)
            LinearGradient(colors: [Ink.navy.opacity(0.48), Ink.periwinkle.opacity(0.24), Ink.lilac.opacity(0.19)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Ink.lilac.opacity(0.25), .clear], center: .bottomTrailing, startRadius: 40, endRadius: 700)
            RadialGradient(colors: [Ink.paleBlue.opacity(0.18), .clear], center: .topLeading, startRadius: 40, endRadius: 600)
            if overview.isShown { DreamyBackdrop(tint: Ink.lilac) }
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .top) {
            dateAndSummary
            Spacer(minLength: 20)
            search
        }
    }

    /// What's been typed; typing anywhere searches.
    private var search: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
                .foregroundStyle(Ink.paleBlue.opacity(0.7))
            if overview.query.isEmpty {
                Text("type to find a window or tab")
                    .font(Storybook.font(13).italic())
                    .foregroundStyle(.white.opacity(0.4))
            } else {
                Text(overview.query)
                    .font(Storybook.font(14))
                    .foregroundStyle(.white.opacity(0.92))
                Text("\(overview.hits.count) · return to go")
                    .font(Storybook.font(11).italic())
                    .foregroundStyle(Ink.lilac.opacity(0.8))
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 7)
        .background(Capsule().fill(Color.white.opacity(overview.query.isEmpty ? 0.05 : 0.1)))
        .overlay(Capsule().strokeBorder(overview.query.isEmpty ? Ink.paleBlue.opacity(0.14) : Ink.lilac.opacity(0.5), lineWidth: 1))
        .padding(.top, 8)
    }

    private var dateAndSummary: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            VStack(alignment: .leading, spacing: 6) {
                Text(ctx.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(Storybook.font(34, .light))
                    .foregroundStyle(.white.opacity(0.92))
                HStack(spacing: 14) {
                    Text(summary)
                        .font(Storybook.font(14).italic())
                        .foregroundStyle(Ink.paleBlue.opacity(0.75))
                    if let end = timer.endsAt, !timer.isRinging {
                        Label("\(timer.task ?? "timer") · \(Countdown.short(end.timeIntervalSince(ctx.date))) left",
                              systemImage: "hourglass")
                            .font(Storybook.font(13))
                            .foregroundStyle(Ink.lilac)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Ink.lilac.opacity(0.12)))
                    }
                    if !unmatchedWaiting.isEmpty {
                        Label("a coding agent is waiting in \(unmatchedWaiting.joined(separator: ", "))", systemImage: "sparkle")
                            .font(Storybook.font(13))
                            .foregroundStyle(Ink.lilac)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Ink.lilac.opacity(0.12)))
                    }
                }
            }
        }
    }

    /// Waiting projects with no window that shows them (e.g. titles not readable).
    private var unmatchedWaiting: [String] {
        let titles = overview.spaces.flatMap(\.windows).map(\.title)
        return waiting.folders.filter { folder in
            !titles.contains { WaitingMarkers.isWaiting(windowTitle: $0, folders: [folder]) }
        }
    }

    private var summary: String {
        let d = overview.spaces.count, w = overview.windowCount, t = overview.tabCount
        var parts = ["\(d) \(d == 1 ? "desktop" : "desktops")", "\(w) \(w == 1 ? "window" : "windows")"]
        if t > 0 { parts.append("\(t) \(t == 1 ? "tab" : "tabs")") }
        return parts.joined(separator: " · ")
    }

    private var cards: some View {
        GeometryReader { geo in
            let n = CGFloat(max(1, overview.visibleSpaces.count))
            let width = min(250, max(180, (geo.size.width - 14 * (n - 1)) / n))
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(overview.visibleSpaces) { space in
                        SpaceCard(space: space, overview: overview, waiting: waiting)
                            .frame(width: width)
                    }
                }
                .onDrop(of: [.plainText], isTargeted: nil) { _ in overview.finishDrags(); return true }
                .padding(.top, 34)   // room for the pets sitting on the current card
                .padding(.bottom, 20)
                .frame(minWidth: geo.size.width, alignment: .center)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Text("type to search · drag desktops to reorder, windows to restack or move · hover a name to rename · esc to tuck it away")
                .font(Storybook.font(12).italic())
                .foregroundStyle(.white.opacity(0.4))
            if let note = overview.note {
                Text(note)
                    .font(Storybook.font(12).italic())
                    .foregroundStyle(Ink.lilac)
            }
            if !overview.canControl {
                Button { overview.askForControl() } label: {
                    Text("allow moving windows")
                        .font(Storybook.font(12))
                        .foregroundStyle(Ink.navy)
                        .padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Capsule().fill(Ink.paleBlue.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help("Needs Accessibility permission (rebuilding the app can reset it)")
            }
        }
    }
}

/// One desktop: its name, then its windows (Chrome windows list their tabs).
struct SpaceCard: View {
    let space: OverviewSpace
    @ObservedObject var overview: Overview
    @ObservedObject var waiting: WaitingWatcher

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if overview.renaming == space.key {
                RenameField(text: space.name, placeholder: space.usualName) { overview.rename(space.key, to: $0) }
                    .frame(height: 24)
            } else {
            Button { overview.go(to: space) } label: {
                HStack(alignment: .center) {
                    Text(space.name)
                        .font(Storybook.font(17))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    if overview.hoveredCard == space.key {
                        Button { overview.renaming = space.key } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Ink.paleBlue.opacity(0.85))
                                .frame(width: 26, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Rename this desktop")
                    }
                    if space.windows.contains(where: { WaitingMarkers.isWaiting(windowTitle: $0.title, folders: waiting.folders) }) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Ink.lilac)
                            .help("A coding agent is waiting on you here")
                    }
                    Spacer()
                }
                .frame(height: 24)   // the same with or without the pencil, so nothing jumps
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(space.isCurrent ? "" : "Go to \(space.name)")
            }

            if space.windows.isEmpty {
                Text("nothing here yet")
                    .font(Storybook.font(13).italic())
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.top, 4)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(space.windows) { window in
                        WindowRow(window: window, overview: overview,
                                  isWaiting: WaitingMarkers.isWaiting(windowTitle: window.title, folders: waiting.folders))
                            // Drag a window onto another to change which is in front, or onto
                            // another desktop to move it there.
                            .opacity(overview.draggingWindow?.id == window.id ? 0.45 : 1)
                            .onDrag {
                                overview.draggingWindow = window
                                return NSItemProvider(object: "window \(window.id)" as NSString)
                            }
                            .onDrop(of: [.plainText], delegate: WindowDrop(target: window, overview: overview))
                    }
                }
            }
        }
        .padding(13)
        .frame(minHeight: 120, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(space.isCurrent ? 0.09 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(overview.windowDropSpace == space.id ? Ink.lilac.opacity(0.9)
                              : space.isCurrent ? Ink.lilac.opacity(0.55) : Ink.paleBlue.opacity(0.14),
                              lineWidth: overview.windowDropSpace == space.id ? 2 : 1)
        )
        .shadow(color: space.isCurrent ? Ink.lilac.opacity(0.25) : .clear, radius: 18)
        .overlay(alignment: .topTrailing) {
            if space.isCurrent {
                SittingPets(overview: overview).offset(x: -18, y: -33)
            }
        }
        .opacity(overview.dragging == space.key ? 0.55 : 1)
        .onHover { inside in
            if inside { overview.hoveredCard = space.key } else if overview.hoveredCard == space.key { overview.hoveredCard = nil }
        }
        .contextMenu {
            Button("Rename…") { overview.renaming = space.key }
        }
        // Drag a card onto another to take its place (the overview's order only); a window
        // dropped on another desktop's card moves there.
        .onDrag {
            overview.dragging = space.key
            return NSItemProvider(object: space.key as NSString)
        }
        .onDrop(of: [.plainText], delegate: CardDrop(space: space, overview: overview))
    }
}

/// Moves a dragged card into place as it passes over the others; lights up a desktop while a
/// window from another desktop is dragged over it.
struct CardDrop: DropDelegate {
    let space: OverviewSpace
    let overview: Overview

    func dropEntered(info: DropInfo) {
        if overview.dragging != nil {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { overview.moveDragged(onto: space.key) }
            return
        }
        guard let w = overview.draggingWindow else { return }
        overview.windowDropSpace = w.spaceID == space.id ? nil : space.id
    }
    func dropExited(info: DropInfo) {
        if overview.windowDropSpace == space.id { overview.windowDropSpace = nil }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func validateDrop(info: DropInfo) -> Bool { overview.dragging != nil || overview.draggingWindow != nil }
    func performDrop(info: DropInfo) -> Bool {
        // A window dropped on another desktop's card goes to that desktop.
        if let w = overview.draggingWindow, w.spaceID != space.id { overview.carry(w, to: space) }
        overview.finishDrags()
        return true
    }
}

/// A window row dropped on another row: same desktop restacks, another desktop carries it there.
struct WindowDrop: DropDelegate {
    let target: OverviewWindow
    let overview: Overview

    func dropEntered(info: DropInfo) {
        // A desktop card passing over this row: move the card, as if over the card itself.
        if overview.dragging != nil, let key = overview.spaces.first(where: { $0.id == target.spaceID })?.key {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { overview.moveDragged(onto: key) }
            return
        }
        guard let w = overview.draggingWindow else { return }
        overview.windowDropSpace = w.spaceID == target.spaceID ? nil : target.spaceID
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func validateDrop(info: DropInfo) -> Bool { overview.draggingWindow != nil || overview.dragging != nil }
    func performDrop(info: DropInfo) -> Bool {
        defer { overview.finishDrags() }
        guard let w = overview.draggingWindow, w.id != target.id else { return true }
        if w.spaceID == target.spaceID {
            overview.restack(w, onto: target)
        } else if let space = overview.spaces.first(where: { $0.id == target.spaceID }) {
            overview.carry(w, to: space)
        }
        return true
    }
}

/// The name being typed for a desktop. Return or clicking away keeps it; esc keeps the old one;
/// a blank name goes back to the usual one.
struct RenameField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let onDone: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(original: text, onDone: onDone) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.font = NSFont(descriptor: NSFont.systemFont(ofSize: 17).fontDescriptor.withDesign(.serif) ?? NSFont.systemFont(ofSize: 17).fontDescriptor, size: 17)
        field.delegate = context.coordinator
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {}

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let original: String
        let onDone: (String) -> Void
        private var finished = false
        init(original: String, onDone: @escaping (String) -> Void) { self.original = original; self.onDone = onDone }

        private func finish(_ value: String) {
            guard !finished else { return }
            finished = true
            onDone(value)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) { finish(original); return true }
            if selector == #selector(NSResponder.insertNewline(_:)) { finish(control.stringValue); return true }
            return false
        }

        func controlTextDidEndEditing(_ note: Notification) {
            finish((note.object as? NSTextField)?.stringValue ?? original)
        }
    }
}

struct WindowRow: View {
    let window: OverviewWindow
    @ObservedObject var overview: Overview
    var isWaiting = false

    private static let shownTabs = 6

    var body: some View {
        let tabs = overview.visibleTabs(for: window)
        let open = overview.expanded.contains(window.id) || !overview.query.isEmpty
        VStack(alignment: .leading, spacing: 1) {
            row(id: "w\(window.id)", action: { overview.focus(window) }) {
                HStack(spacing: 9) {
                    Image(nsImage: Self.icon(for: window.pid))
                        .resizable().frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(window.title ?? tabs.first(where: \.isActive)?.title ?? window.app)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                        if isWaiting {
                            Text("waiting on you")
                                .font(Storybook.font(11).italic())
                                .foregroundStyle(Ink.lilac)
                        } else if window.title != nil || !tabs.isEmpty {
                            Text(tabs.isEmpty ? window.app : "\(window.app) · \(tabs.count) \(tabs.count == 1 ? "tab" : "tabs")")
                                .font(.system(size: 10.5, design: .rounded))
                                .foregroundStyle(Ink.paleBlue.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                }
            }
            ForEach(open ? tabs : Array(tabs.prefix(Self.shownTabs))) { tab in
                tabRow(tab)
            }
            if tabs.count > Self.shownTabs && overview.query.isEmpty {
                Button {
                    if open { overview.expanded.remove(window.id) } else { overview.expanded.insert(window.id) }
                } label: {
                    Text(open ? "fewer" : "\(tabs.count - Self.shownTabs) more…")
                        .font(Storybook.font(11.5).italic())
                        .foregroundStyle(Ink.lilac.opacity(0.85))
                        .padding(.leading, 38).padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tabRow(_ tab: BrowserTab) -> some View {
        let key = "t\(window.id).\(tab.index)"
        return row(id: key, action: { overview.focus(window, tab: tab) }) {
            HStack(spacing: 7) {
                Circle()
                    .fill(tab.isActive ? Ink.lilac : Ink.paleBlue.opacity(0.35))
                    .frame(width: 5, height: 5)
                Text(tab.title.isEmpty ? tab.host : tab.title)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(.white.opacity(tab.isActive ? 0.85 : 0.65))
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if overview.hovered == key {
                    Button { overview.close(tab, in: window) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Ink.paleBlue.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("Close tab")
                }
            }
            .padding(.leading, 30)
            .help(tab.host)
        }
    }

    /// A row that lights up under the pointer and does `action` when clicked.
    private func row<Content: View>(id: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(overview.hovered == id || overview.selectedKey == id ? Color.white.opacity(0.1)
                      : isWaiting && id.hasPrefix("w") ? Ink.lilac.opacity(0.12) : .clear))
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { inside in
                if inside { overview.hovered = id } else if overview.hovered == id { overview.hovered = nil }
            }
    }

    private static func icon(for pid: pid_t) -> NSImage {
        NSRunningApplication(processIdentifier: pid)?.icon ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage()
    }
}

/// The pets perched on the current desktop's card. Click them for a hop.
struct SittingPets: View {
    @ObservedObject var overview: Overview

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let time = ctx.date.timeIntervalSinceReferenceDate
            let poked = overview.pokedAt.map { ctx.date.timeIntervalSince($0) } ?? .infinity
            let mood: CreatureMood = poked < 1.6 ? .happy : .idle
            Canvas { g, size in
                func hop(_ delay: Double, _ height: Double) -> Double {
                    let p = (poked - delay) / 0.45
                    return (0..<1).contains(p) ? sin(p * .pi) * height : 0
                }
                let feet = size.height - 1
                FriendPainter(mood: mood, lift: hop(0.1, 9), t: time).paint(&g, center: CGPoint(x: size.width - 40, y: feet))
                PetPainter(mood: mood, lift: hop(0, 12), t: time).paint(&g, center: CGPoint(x: size.width - 16, y: feet))
            }
        }
        .frame(width: 64, height: 40)
        .scaleEffect(1.3, anchor: .bottom)
        .contentShape(Rectangle().inset(by: 6).offset(y: 8))
        .onTapGesture { overview.poke() }
        .help("boop")
    }
}

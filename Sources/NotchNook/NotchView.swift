import AppKit
import SwiftUI
import NotchNookCore

/// Black shape that grows out of the notch. Closed, it matches the notch (invisible on
/// a notched Mac); open, it's the drawer.
struct NotchView: View {
    @ObservedObject var drawer: DrawerModel
    @ObservedObject var player: SpotifyPlayer
    let pet: Pet
    @ObservedObject var airPods: AirPodsControl
    @ObservedObject var waiting: WaitingWatcher
    @ObservedObject var timer: FocusTimer
    @ObservedObject var mirror: CameraMirror
    @ObservedObject var shelf: ShelfModel
    @ObservedObject var battery: MacBattery
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var videoSpeed: VideoSpeed
    let lyrics: LyricsModel

    private let flare: CGFloat = 8   // little outward curve where the shape meets the menu bar

    var body: some View {
        let open = drawer.isOpen
        let notch = drawer.notchSize
        let plugged = !open && battery.justPluggedIn
        let ears = !open && (timer.isActive || plugged)
        let width = open ? DrawerModel.openWidth : notch.width + flare * 2 + (ears ? DrawerModel.earWidth * 2 : 0)
        let height = open ? notch.height + DrawerModel.contentHeight(for: drawer.tab) : notch.height
        let shape = DrawerShape(flare: flare, bottomRadius: open ? 24 : 10)

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                shape
                    .fill(Color.black)
                    .overlay(dreamy.clipShape(shape))
                    // On Macs without a notch, keep the closed pill subtle.
                    .opacity(open || drawer.hasHardwareNotch || ears ? 1 : 0.85)

                if plugged {
                    ChargeEars(battery: battery, notchWidth: notch.width, height: notch.height)
                        .transition(.opacity)
                } else if ears {
                    TimerEars(timer: timer, notchWidth: notch.width, height: notch.height)
                        .transition(.opacity)
                }
                if open {
                    // Tabs on the left of the notch, a running timer on its right.
                    HStack {
                        TabBar(drawer: drawer, timer: timer)
                        Spacer()
                        // Batteries sit by the AirPods button on the music tab; elsewhere, the running timer.
                        if drawer.tab == .music {
                            VideoSpeedPill(speed: videoSpeed)
                            BatteryBadges(airPods: airPods, battery: battery, hidden: videoSpeed.note != nil || videoSpeed.hovering)
                        } else if drawer.tab != .timer {
                            if drawer.tab == .lyrics { SongLabel(player: player) }
                            TimerBadge(timer: timer)
                        }
                    }
                    .frame(height: notch.height)
                    .padding(.horizontal, flare + 12)
                    .transition(.opacity)

                    content
                        .padding(.top, notch.height + 4)
                        .padding(.horizontal, flare + 18)
                        .padding(.bottom, 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
                if open && drawer.tab == .music {
                    AirPodsButton(airPods: airPods)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(.trailing, flare + 12)
                        .padding(.bottom, 10)
                        .transition(.opacity)
                }
            }
            .frame(width: width, height: height)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) {
            // Your coding agent is waiting on you: the creature peeks down from under the closed
            // notch, just its ears and eyes showing. The clipped box is the notch's bottom edge.
            ZStack(alignment: .top) {
                if waiting.isWaiting && !open {
                    PeekingPet().transition(.move(edge: .top))
                }
            }
            .frame(width: PeekingPet.size.width, height: PeekingPet.size.height, alignment: .top)
            .clipped()
            // Scoped to the peek only, so it doesn't slow down the drawer opening.
            .animation(.easeInOut(duration: 0.9), value: waiting.isWaiting)
            .offset(x: drawer.notchSize.width / 2 - PeekingPet.size.width / 2 - 6, y: drawer.notchSize.height)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var content: some View {
        switch drawer.tab {
        case .music: NowPlayingCard(player: player, pet: pet, airPods: airPods)
        case .lyrics: LyricsCard(player: player, lyrics: lyrics, pet: pet)
        case .timer: TimerCard(timer: timer)
        case .clips: ClipboardCard(history: clipboard)
        case .shelf: ShelfCard(shelf: shelf, drawer: drawer)
        case .mirror: MirrorCard(mirror: mirror)
        }
    }

    /// Soft washes of the album's colour and a warm haze, with drifting motes of light.
    @ViewBuilder private var dreamy: some View {
        if drawer.isOpen {
            // Album colour and a warm haze for music; pastel blue and lilac for the timer and mirror.
            let music = drawer.tab == .music || drawer.tab == .lyrics
            let album = player.accent.map { Color(nsColor: $0) } ?? Color(red: 1, green: 0.85, blue: 0.65)
            let accent = music ? album : timer.isRinging ? Ink.lilac : Ink.periwinkle
            let haze = music ? Color(red: 1, green: 0.88, blue: 0.7) : Ink.lilac
            ZStack {
                RadialGradient(colors: [accent.opacity(0.4), .clear], center: .bottomLeading, startRadius: 10, endRadius: 340)
                RadialGradient(colors: [haze.opacity(music ? 0.12 : 0.16), .clear],
                               center: UnitPoint(x: 0.8, y: 1.1), startRadius: 0, endRadius: 220)
                if music {
                    MusicWaves(tint: album, pet: pet, playing: player.snapshot?.state == .playing)
                        .transition(.opacity)
                }
                DreamyBackdrop(tint: accent.opacity(0.9))
            }
            .animation(.easeInOut(duration: 0.8), value: player.accent)
            .animation(.easeInOut(duration: 0.8), value: drawer.tab)
        }
    }
}

/// The creature hanging upside down over the notch's edge, peeking at you. Only the top of
/// its head shows: ears, sprout and eyes. It sways a little and blinks.
struct PeekingPet: View {
    static let size = CGSize(width: 44, height: 20)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let dip = 0.8 * sin(t * 0.9)   // slow breath in and out of the notch
                ctx.translateBy(x: 0, y: dip)
                ctx.scaleBy(x: 1, y: -1)       // upside down: y flips, so +10 means 10pt above the edge
                // Feet land 10pt above the edge, so only the crown (about 9pt) pokes out.
                PetPainter(mood: .idle, lift: 0, t: t)
                    .paint(&ctx, center: CGPoint(x: size.width / 2 + sin(t * 0.7) * 0.6, y: 10))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

struct DrawerShape: Shape {
    var flare: CGFloat
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = flare
        let r = min(bottomRadius, (rect.width - 2 * f) / 2, rect.height - f)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f, y: rect.minY + f), control: CGPoint(x: rect.minX + f, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + f, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f + r, y: rect.maxY), control: CGPoint(x: rect.minX + f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - f, y: rect.maxY - r), control: CGPoint(x: rect.maxX - f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - f, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct NowPlayingCard: View {
    @ObservedObject var player: SpotifyPlayer
    let pet: Pet
    @ObservedObject var airPods: AirPodsControl

    var body: some View {
        switch player.status {
        case .notRunning:
            EmptyState(symbol: "moon.zzz.fill", title: "Spotify is asleep", action: ("Open Spotify", player.openSpotify))
        case .needsPermission:
            EmptyState(
                symbol: "lock.fill",
                title: "Allow Notch Nook to control Spotify",
                action: ("Open Settings", player.openAutomationSettings)
            )
        case .failed(let message):
            EmptyState(symbol: "exclamationmark.triangle.fill", title: message, action: nil)
        case .ready:
            if let snap = player.snapshot, let track = snap.track {
                playing(snap, track)
            } else {
                EmptyState(symbol: "music.note", title: "Nothing playing", action: nil)
            }
        }
    }

    private func playing(_ snap: PlaybackSnapshot, _ track: Track) -> some View {
        HStack(spacing: 14) {
            Group {
                if let art = player.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Color.white.opacity(0.08))
                        .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.4)))
                }
            }
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)

                // Extra headroom so the pet can sit on the bar without covering the artist.
                ProgressRow(snapshot: snap, tint: player.accent.map { Color(nsColor: $0) } ?? .orange, player: player, pet: pet)
                    .padding(.top, 15)

                HStack(spacing: 22) {
                    ControlButton(symbol: "backward.fill", size: 13) { pet.react(); player.previous() }
                    ControlButton(symbol: snap.state == .playing ? "pause.fill" : "play.fill", size: 18) { pet.react(); player.playPause() }
                    ControlButton(symbol: "forward.fill", size: 13) { pet.react(); player.next() }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct ProgressRow: View {
    let snapshot: PlaybackSnapshot
    let tint: Color
    let player: SpotifyPlayer
    let pet: Pet

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let progress = snapshot.progress(at: context.date)
            HStack(spacing: 8) {
                Text(formatTime(snapshot.position(at: context.date)))
                GeometryReader { geo in
                    let playhead = geo.size.width * progress
                    ZStack(alignment: .leading) {
                        // What's left of the song: a calm, faint line.
                        Capsule().fill(Color.white.opacity(0.18))
                            .frame(width: max(0, geo.size.width - playhead), height: 2.5)
                            .offset(x: playhead)
                        // What's been played: a thin line with a calm, steady wave drifting along it,
                        // easing flat when the song pauses and right where the pets stand.
                        let level = pet.waveLevel(playing: snapshot.state == .playing, now: context.date)
                        let t = context.date.timeIntervalSinceReferenceDate
                        Canvas { ctx, size in
                            ctx.stroke(Self.wave(playhead: playhead, mid: size.height / 2, level: level, t: t), with: .color(tint),
                                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        }
                        .frame(height: 12)
                    }
                    .frame(height: 4)
                    .overlay(alignment: .bottomLeading) {
                        petLayer(barWidth: geo.size.width, progress: progress, now: context.date)
                    }
                }
                .frame(height: 4)
                Text(formatTime(snapshot.track?.duration ?? 0))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private static let petBox = CGSize(width: 48, height: 52)

    /// The played line: one gentle sine wave, slowly drifting.
    static func wave(playhead: Double, mid: Double, level: Double, t: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: mid))
        for x in stride(from: 0.0, through: playhead, by: 2) {
            let taper = min(1, (playhead - x) / 16) * min(1, x / 12)
            path.addLine(to: CGPoint(x: x, y: mid - sin(x / 46 * 2 * .pi - t * 2) * 2.5 * level * taper))
        }
        path.addLine(to: CGPoint(x: playhead, y: mid))
        return path
    }

    private func petLayer(barWidth: CGFloat, progress: Double, now: Date) -> some View {
        let playhead = barWidth * progress
        let pos = pet.update(targetX: playhead, now: now)
        let friend = pet.updateFriend(playheadX: playhead, now: now)
        let mood = pet.mood(player: player, now: now)
        let t = now.timeIntervalSinceReferenceDate
        return ZStack(alignment: .bottomLeading) {
            critter(x: friend.x) { ctx, size in
                FriendPainter(mood: mood, lift: friend.lift, t: t)
                    .paint(&ctx, center: CGPoint(x: size.width / 2, y: size.height - 2))
            }
            critter(x: pos.x) { ctx, size in
                PetPainter(mood: mood, lift: pos.lift, t: t)
                    .paint(&ctx, center: CGPoint(x: size.width / 2, y: size.height - 2))
            }
        }
    }

    private func critter(x: Double, draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        let box = Self.petBox
        return Canvas { ctx, size in draw(&ctx, size) }
            .frame(width: box.width, height: box.height)
            .contentShape(Rectangle().inset(by: 12).offset(y: 10))
            .onTapGesture { pet.poke() }
            .help("boop")
            .offset(x: x - box.width / 2, y: 2)
    }
}

/// AirPods icon in the drawer's corner, shown only while AirPods with noise control are
/// connected. Opens a native menu (a SwiftUI Menu draws its icon dark, invisible on the black drawer).
struct AirPodsButton: View {
    @ObservedObject var airPods: AirPodsControl

    var body: some View {
        if !airPods.modes.isEmpty {
            ControlButton(symbol: "airpodspro", size: 12) { AirPodsMenu.show(airPods) }
                .help(airPods.mode.map { "AirPods: \($0.name)" } ?? "AirPods noise control")
        }
    }
}

@MainActor
private final class AirPodsMenu: NSObject {
    private let airPods: AirPodsControl
    private init(_ airPods: AirPodsControl) { self.airPods = airPods }
    /// Menu items hold their target weakly, and the click is delivered after popUp returns,
    /// so keep the current target alive until the next menu replaces it.
    private static var current: AirPodsMenu?

    static func show(_ airPods: AirPodsControl) {
        airPods.refresh()
        let target = AirPodsMenu(airPods)
        current = target
        let menu = NSMenu()
        if let name = airPods.name {
            menu.addItem(NSMenuItem(title: name, action: nil, keyEquivalent: ""))
            menu.addItem(.separator())
        }
        for mode in airPods.modes {
            let item = NSMenuItem(title: mode.name, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = target
            item.tag = mode.rawValue
            item.state = mode == airPods.mode ? .on : .off
            menu.addItem(item)
        }
        if let problem = airPods.problem {
            menu.addItem(.separator())
            let fix = NSMenuItem(title: problem + "\u{2026}", action: #selector(openSettings), keyEquivalent: "")
            fix.target = target
            menu.addItem(fix)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func pick(_ item: NSMenuItem) {
        if let mode = ListeningMode(rawValue: item.tag) { airPods.set(mode) }
    }

    @objc private func openSettings() { airPods.openAccessibilitySettings() }
}

// Note: no @State anywhere. The Command Line Tools ship without the SwiftUI macro
// plugin, so @State fails to build; keep view state in ObservableObjects instead.
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    init(symbol: String, size: CGFloat, action: @escaping () -> Void) {
        self.symbol = symbol
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 30, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.9))
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let action: (String, () -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.7))
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(2)
            Spacer(minLength: 8)
            if let action {
                Button(action.0, action: action.1)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

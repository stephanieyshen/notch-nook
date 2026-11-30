import SwiftUI
import NotchNookCore

/// Black shape that grows out of the notch. Closed, it matches the notch (invisible on
/// a notched Mac); open, it's the drawer.
struct NotchView: View {
    @ObservedObject var drawer: DrawerModel
    @ObservedObject var player: SpotifyPlayer

    private let flare: CGFloat = 8   // little outward curve where the shape meets the menu bar

    var body: some View {
        let open = drawer.isOpen
        let width = open ? DrawerModel.openWidth : drawer.notchSize.width + flare * 2
        let height = open ? drawer.notchSize.height + DrawerModel.contentHeight : drawer.notchSize.height

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DrawerShape(flare: flare, bottomRadius: open ? 24 : 10)
                    .fill(Color.black)
                    .overlay(glow.clipShape(DrawerShape(flare: flare, bottomRadius: open ? 24 : 10)))
                    // On Macs without a notch, keep the closed pill subtle.
                    .opacity(open || drawer.hasHardwareNotch ? 1 : 0.85)

                if open {
                    NowPlayingCard(player: player)
                        .padding(.top, drawer.notchSize.height + 4)
                        .padding(.horizontal, flare + 18)
                        .padding(.bottom, 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(width: width, height: height)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Warm wash of the album's colour along the bottom of the drawer.
    @ViewBuilder private var glow: some View {
        if drawer.isOpen, let accent = player.accent, player.status == .ready {
            RadialGradient(
                colors: [Color(nsColor: accent).opacity(0.38), .clear],
                center: .bottomLeading, startRadius: 10, endRadius: 320
            )
            .animation(.easeInOut(duration: 0.6), value: accent)
        }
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

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)

                ProgressRow(snapshot: snap, tint: player.accent.map { Color(nsColor: $0) } ?? .orange)
                    .padding(.top, 4)

                HStack(spacing: 22) {
                    ControlButton(symbol: "backward.fill", size: 13, action: player.previous)
                    ControlButton(symbol: snap.state == .playing ? "pause.fill" : "play.fill", size: 18, action: player.playPause)
                    ControlButton(symbol: "forward.fill", size: 13, action: player.next)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
        }
    }
}

struct ProgressRow: View {
    let snapshot: PlaybackSnapshot
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let progress = snapshot.progress(at: context.date)
            HStack(spacing: 8) {
                Text(formatTime(snapshot.position(at: context.date)))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule().fill(tint).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 4)
                Text(formatTime(snapshot.track?.duration ?? 0))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }
}

// Note: no @State anywhere. The Command Line Tools ship without the SwiftUI macro
// plugin, so @State fails to build; keep view state in ObservableObjects instead.
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 30, height: 24)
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

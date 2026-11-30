import SwiftUI
import NotchNookCore

/// Black shape that grows out of the notch. Closed, it matches the notch (invisible on
/// a notched Mac); open, it's the drawer with the painted nook inside.
struct NotchView: View {
    @ObservedObject var drawer: DrawerModel
    let player: SpotifyPlayer
    let nook: NookModel

    private let flare: CGFloat = 8   // little outward curve where the shape meets the menu bar

    var body: some View {
        let open = drawer.isOpen
        let width = open ? DrawerModel.openWidth : drawer.notchSize.width + flare * 2
        let height = open ? drawer.notchSize.height + DrawerModel.contentHeight : drawer.notchSize.height

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DrawerShape(flare: flare, bottomRadius: open ? 26 : 10)
                    .fill(Color.black)
                    // On Macs without a notch, keep the closed pill subtle.
                    .opacity(open || drawer.hasHardwareNotch ? 1 : 0.85)
                    .shadow(color: .black.opacity(open ? 0.4 : 0), radius: 12, y: 6)

                if open {
                    NookDrawer(nook: nook, player: player, weather: nook.weather, notchSize: drawer.notchSize)
                        .padding(.horizontal, flare + 10)
                        .padding(.bottom, 10)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(width: width, height: height)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

// MARK: - Drawer content

/// Header beside the notch (date, weather), then the painted window.
struct NookDrawer: View {
    @ObservedObject var nook: NookModel
    @ObservedObject var player: SpotifyPlayer
    @ObservedObject var weather: WeatherService
    let notchSize: CGSize

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: notchSize.height)
            GeometryReader { geo in
                board(size: geo.size)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .padding(.top, 2)
        }
    }

    private var header: some View {
        HStack {
            Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .font(Fonts.hand(13))
            Spacer(minLength: notchSize.width + 20)
            // Only once real weather has arrived; the painting guesses until then.
            if let temp = weather.temperature, let isDay = weather.isDay {
                HStack(spacing: 5) {
                    Image(systemName: weather.condition.symbol(night: !isDay))
                        .symbolRenderingMode(.multicolor)
                    Text("\(Int(temp.rounded()))°").font(Fonts.soft(12))
                    Text(weather.condition.label).font(Fonts.hand(13))
                }
            }
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .padding(.top, 2)
    }

    /// The painting, with the cards, Pip, moods and plant pot sitting on it.
    private func board(size: CGSize) -> some View {
        let spiritX = SceneLayout.spiritX(width: size.width)
        let groundY = SceneLayout.groundY(x: spiritX, width: size.width, height: size.height)
        let spiritScale: CGFloat = 0.9
        let nook = self.nook
        return ZStack(alignment: .topLeading) {
            PaintedScene(state: { nook.sceneState(now: Date()) })

            PaperNowPlaying(player: player)
                .frame(width: 250, height: 92)
                .padding(.leading, 12).padding(.top, 12)

            NoteCard(nook: nook)
                .frame(width: 178, height: 84)
                .rotationEffect(.degrees(-1.8))
                .position(x: size.width - 14 - 89, y: 14 + 42)

            SpiritView(mood: { nook.creatureMood(at: $0) }, scale: spiritScale)
                .contentShape(Rectangle())
                .onTapGesture { nook.cheer() }
                .help("Pip")
                .position(x: spiritX, y: groundY - SpiritView.baseSize.height * spiritScale / 2 + 6 * spiritScale)

            MoodRow(nook: nook)
                .padding(.leading, 12)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 10)

            FocusPlantView(model: nook)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 14)
                .padding(.bottom, 8)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - Now playing

struct PaperNowPlaying: View {
    @ObservedObject var player: SpotifyPlayer

    var body: some View {
        Group {
            switch player.status {
            case .notRunning:
                message(symbol: "moon.zzz.fill", title: "Spotify is asleep", button: ("Open Spotify", player.openSpotify))
            case .needsPermission:
                message(symbol: "lock.fill", title: "Let Notch Nook control Spotify", button: ("Open Settings", player.openAutomationSettings))
            case .failed(let text):
                message(symbol: "exclamationmark.triangle.fill", title: text, button: nil)
            case .ready:
                if let snap = player.snapshot, let track = snap.track {
                    playing(snap, track)
                } else {
                    message(symbol: "music.note", title: "Nothing playing", button: nil)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(PaperCard())
    }

    private func playing(_ snap: PlaybackSnapshot, _ track: Track) -> some View {
        HStack(spacing: 10) {
            Group {
                if let art = player.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(Palette.inkSoft.c(0.2))
                        .overlay(Image(systemName: "music.note").foregroundStyle(Palette.inkSoft.c()))
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).font(Fonts.soft(13)).lineLimit(1)
                Text(track.artist).font(Fonts.soft(11, weight: .regular)).foregroundStyle(Palette.inkSoft.c()).lineLimit(1)
                ProgressRow(snapshot: snap, tint: Palette.moss.c(), track: Palette.ink.c(0.15), text: Palette.inkSoft.c())
                    .padding(.top, 4)
                HStack(spacing: 16) {
                    ControlButton(symbol: "backward.fill", size: 12, color: Palette.ink.c(), action: player.previous)
                    ControlButton(symbol: snap.state == .playing ? "pause.fill" : "play.fill", size: 16,
                                  color: Palette.ink.c(), action: player.playPause)
                    ControlButton(symbol: "forward.fill", size: 12, color: Palette.ink.c(), action: player.next)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 1)
            }
            .foregroundStyle(Palette.ink.c())
        }
    }

    private func message(symbol: String, title: String, button: (String, () -> Void)?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Palette.inkSoft.c())
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Fonts.hand(13)).foregroundStyle(Palette.ink.c()).lineLimit(2)
                if let button {
                    Button(button.0, action: button.1)
                        .buttonStyle(.plain)
                        .font(Fonts.soft(11))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Palette.ink.c(0.85)))
                        .foregroundStyle(Palette.paper.c())
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct ProgressRow: View {
    let snapshot: PlaybackSnapshot
    let tint: Color
    var track: Color = .white.opacity(0.15)
    var text: Color = .white.opacity(0.5)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let progress = snapshot.progress(at: context.date)
            HStack(spacing: 6) {
                Text(formatTime(snapshot.position(at: context.date)))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(track)
                        Capsule().fill(tint).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 4)
                Text(formatTime(snapshot.track?.duration ?? 0))
            }
            .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(text)
        }
    }
}

// Note: no @State anywhere. The Command Line Tools ship without the SwiftUI macro
// plugin, so @State fails to build; keep view state in ObservableObjects instead.
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var color: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 26, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(color: color))
    }
}

struct PressStyle: ButtonStyle {
    var color: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(color.opacity(configuration.isPressed ? 0.6 : 0.95))
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Daily note

/// A taped-on paper slip with today's line. Pencil to write your own.
struct NoteCard: View {
    @ObservedObject var nook: NookModel

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 2) {
                if nook.isEditingNote {
                    NoteField(text: $nook.draft, onCommit: nook.commitNote, onCancel: nook.cancelNote)
                } else {
                    Text(nook.noteText)
                        .font(Fonts.hand(nook.noteText.count > 44 ? 12 : 14))
                        .fixedSize(horizontal: false, vertical: true)
                        .onTapGesture(count: 2) { nook.beginEditingNote() }
                }
                Spacer(minLength: 0)
                Text(nook.isEditingNote ? "return to save · esc to cancel" : (nook.noteIsCustom ? "— you, today" : "— today's note"))
                    .font(Fonts.hand(9))
                    .foregroundStyle(Palette.inkSoft.c())
            }
            .foregroundStyle(Palette.ink.c())
            .padding(.leading, 11).padding(.trailing, 18).padding(.top, 11).padding(.bottom, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Button(action: nook.isEditingNote ? nook.commitNote : nook.beginEditingNote) {
                Image(systemName: nook.isEditingNote ? "checkmark" : "pencil")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.inkSoft.c())
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(nook.isEditingNote ? "Save" : "Write today's note")
        }
        .background(
            Palette.paper.c(0.96)
                .overlay(LinearGradient(colors: [.clear, RGB(0xE9D8B4).c(0.35)], startPoint: .top, endPoint: .bottom))
        )
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        .overlay(alignment: .top) {
            // a strip of washi tape
            Rectangle().fill(RGB(0xE7B8A6).c(0.75))
                .frame(width: 46, height: 12)
                .rotationEffect(.degrees(3))
                .offset(y: -6)
        }
    }
}

// MARK: - Moods

struct MoodRow: View {
    @ObservedObject var nook: NookModel

    var body: some View {
        HStack(spacing: 5) {
            ForEach(nook.config.moods) { mood in
                let active = nook.activeMoodID == mood.id
                Button { nook.select(mood) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: mood.symbol).font(.system(size: 9, weight: .semibold))
                        Text(mood.name).font(Fonts.soft(10)).lineLimit(1)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(active ? Palette.paper.c() : Palette.ink.c())
                    .background(active ? Palette.ink.c(0.88) : Palette.paper.c(0.85), in: Capsule())
                    .overlay(Capsule().stroke(Palette.ink.c(0.2), lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(active ? "Back to the real weather" : (mood.playlist.isEmpty ? mood.name : "\(mood.name): play its playlist"))
            }
        }
    }
}

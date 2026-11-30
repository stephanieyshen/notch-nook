import SwiftUI
import AppKit

/// The black shape that grows out of the notch. Top corners flare outward so it melts into the bezel.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let tr = topRadius, br = bottomRadius
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + tr, y: rect.minY + tr), control: CGPoint(x: rect.minX + tr, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + tr, y: rect.maxY - br))
        p.addQuadCurve(to: CGPoint(x: rect.minX + tr + br, y: rect.maxY), control: CGPoint(x: rect.minX + tr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - tr - br, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - tr, y: rect.maxY - br), control: CGPoint(x: rect.maxX - tr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY + tr))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct DrawerRoot: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var spotify: SpotifyController

    private let topRadius: CGFloat = 10
    private let earWidth: CGFloat = 34

    private var showEars: Bool { spotify.isPlaying }

    private var shapeSize: CGSize {
        if model.isExpanded { return model.expandedSize }
        let w = model.notchSize.width + topRadius * 2 + (showEars ? earWidth * 2 : 0)
        return CGSize(width: w, height: model.notchSize.height)
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: topRadius, bottomRadius: model.isExpanded ? 26 : 10)
                .fill(Color.black)
                .frame(width: shapeSize.width, height: shapeSize.height)
                .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)

            if model.isExpanded {
                ExpandedDrawer(topInset: model.notchSize.height, notchWidth: model.notchSize.width)
                    .frame(width: model.expandedSize.width - topRadius * 2, height: model.expandedSize.height)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if showEars {
                CollapsedEars(notchWidth: model.notchSize.width, earWidth: earWidth)
                    .frame(width: shapeSize.width - topRadius * 2, height: model.notchSize.height)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.isExpanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: showEars)
    }
}

/// While collapsed and music is playing: album art on the left of the notch, Pip on the right.
private struct CollapsedEars: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var spotify: SpotifyController
    let notchWidth: CGFloat
    let earWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let art = spotify.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.7))
                }
            }
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .frame(width: earWidth)
            Spacer(minLength: notchWidth)
            SpriteView(mood: .dancing, scale: 0.42).frame(width: earWidth)
        }
    }
}

struct ExpandedDrawer: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var weather: WeatherService
    let topInset: CGFloat
    let notchWidth: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: topInset)
            GeometryReader { geo in
                SceneBoard(size: geo.size)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .contextMenu {
            Button("Edit settings…") { model.openConfig() }
            Button("Reload settings") { model.reloadConfig() }
            Button("Refresh weather") { model.weather.refresh() }
            Divider()
            Button("Quit Notch Nook") { NSApp.terminate(nil) }
        }
    }

    private var header: some View {
        HStack {
            Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .font(Fonts.note(13))
                .foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: notchWidth + 20)
            HStack(spacing: 5) {
                Image(systemName: weather.condition.symbol(night: !weather.isDay))
                    .symbolRenderingMode(.multicolor)
                if let temp = weather.temperature {
                    Text("\(Int(temp.rounded()))°").font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                Text(weather.condition.label).font(Fonts.note(13))
            }
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
    }
}

/// The painted window: scene in the back, cards, Pip and moods on top.
private struct SceneBoard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var weather: WeatherService
    @EnvironmentObject var spotify: SpotifyController
    let size: CGSize

    var body: some View {
        let crestX = size.width * 0.54
        let crestY = PaintedScene.nearHillY(x: crestX, width: size.width, height: size.height)
        ZStack(alignment: .topLeading) {
            PaintedScene(state: sceneState)
            NowPlayingCard()
                .frame(width: 250)
                .padding(.leading, 12).padding(.top, 12)
            NoteCard()
                .frame(width: 196, height: 98)
                .rotationEffect(.degrees(-1.8))
                .position(x: size.width - 12 - 98, y: 12 + 49)
            SpriteView(mood: spriteMood)
                .position(x: crestX, y: crestY - 54 + 30 + 3)
                .onTapGesture { model.poke() }
                .onHover { if $0 { model.poke() } }
            MoodRow()
                .padding(.leading, 12)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 10)
        }
        .frame(width: size.width, height: size.height)
    }

    private var spriteMood: SpriteMood {
        if Date().timeIntervalSince(model.pokedAt) < 2.5 { return .happy }
        if spotify.isPlaying { return .dancing }
        let idle = Date().timeIntervalSince(spotify.lastPlayingAt)
        return idle > model.config.sleepAfterMinutes * 60 ? .sleeping : .idle
    }

    private var sceneState: SceneState {
        let hour = Calendar.current.component(.hour, from: Date())
        var state = SceneState(condition: weather.condition,
                               isNight: !weather.isDay,
                               isDusk: weather.isDay && (hour >= 17 || hour < 8),
                               cloudCover: weather.cloudCover,
                               tint: nil)
        if let mood = model.activeMood {
            if let hex = mood.tint, let v = UInt32(hex, radix: 16) { state.tint = RGB(v) }
            switch mood.scene {
            case "rain": state.condition = .rain; state.cloudCover = 0.9
            case "snow": state.condition = .snow; state.cloudCover = 0.8
            case "fog": state.condition = .fog; state.cloudCover = 0.5
            case "clear": state.condition = .clear; state.cloudCover = 0.2; state.isNight = false; state.isDusk = false
            case "night": state.condition = .clear; state.cloudCover = 0.25; state.isNight = true; state.isDusk = false
            default: break
            }
        }
        return state
    }
}

private struct PaperCard: ViewModifier {
    var opacity: Double = 0.9
    func body(content: Content) -> some View {
        content
            .background(Palette.paper.c(opacity), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.ink.c(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
    }
}

private struct NowPlayingCard: View {
    @EnvironmentObject var spotify: SpotifyController

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Palette.inkSoft.c(0.2))
                if let art = spotify.artwork, spotify.isRunning {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "music.note").font(.system(size: 20)).foregroundStyle(Palette.inkSoft.c())
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                if spotify.isRunning && !spotify.title.isEmpty {
                    Text(spotify.title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                    Text(spotify.artist).font(.system(size: 11, design: .rounded)).foregroundStyle(Palette.inkSoft.c()).lineLimit(1)
                    HStack(spacing: 14) {
                        control("backward.fill") { spotify.previous() }
                        control(spotify.isPlaying ? "pause.fill" : "play.fill", size: 16) { spotify.playPause() }
                        control("forward.fill") { spotify.next() }
                    }
                    .padding(.top, 3)
                } else {
                    Text("Nothing playing").font(Fonts.hand(15))
                    Button(spotify.isRunning ? "Press play in Spotify" : "Open Spotify") { spotify.open() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft.c())
                }
            }
            .foregroundStyle(Palette.ink.c())
            Spacer(minLength: 0)
        }
        .padding(8)
        .modifier(PaperCard())
    }

    private func control(_ symbol: String, size: CGFloat = 13, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 22, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NoteCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var note: DailyNoteStore
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 2) {
                if model.isEditing {
                    TextField("a note for today…", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(Fonts.hand(15))
                        .lineLimit(3)
                        .focused($focused)
                        .onSubmit(finish)
                } else {
                    Text(note.text)
                        .font(Fonts.hand(note.text.count > 40 ? 14 : 16))
                        .lineSpacing(-2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(note.customNote.isEmpty ? "— today's note" : "— you, today")
                    .font(Fonts.note(10))
                    .foregroundStyle(Palette.inkSoft.c())
            }
            .foregroundStyle(Palette.ink.c())
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Button(action: model.isEditing ? finish : begin) {
                Image(systemName: model.isEditing ? "checkmark" : "pencil")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.inkSoft.c())
                    .padding(6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
                .frame(width: 48, height: 13)
                .rotationEffect(.degrees(3))
                .offset(y: -6)
        }
    }

    private func begin() {
        draft = note.customNote
        model.isEditing = true
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0 is NotchPanel }?.makeKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }

    private func finish() {
        note.save(draft)
        model.isEditing = false
        focused = false
    }
}

private struct MoodRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.config.moods) { mood in
                let active = model.activeMoodID == mood.id
                Button { model.select(mood) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mood.symbol).font(.system(size: 10, weight: .semibold))
                        Text(mood.name).font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .foregroundStyle(active ? Palette.paper.c() : Palette.ink.c())
                    .background(active ? Palette.ink.c(0.88) : Palette.paper.c(0.82), in: Capsule())
                    .overlay(Capsule().stroke(Palette.ink.c(0.2), lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(mood.playlist.isEmpty ? mood.name : "\(mood.name): plays \(mood.playlist)")
            }
        }
    }
}

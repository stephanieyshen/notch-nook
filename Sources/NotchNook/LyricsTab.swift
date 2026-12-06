import Foundation
import SwiftUI
import NotchNookCore

/// Lyrics for the Spotify track, from lrclib.net (free, no account). Fetched only while the lyrics
/// tab is open, once per track, off the main thread. Only the title, artist, album and length are sent.
@MainActor
final class LyricsModel: ObservableObject {
    enum State: Equatable {
        case idle, loading
        case synced([LyricLine])
        case plain(String)
        case instrumental, missing, failed
    }

    @Published private(set) var state = State.idle
    private var key: String?
    private var cache: [String: State] = [:]
    private var task: Task<Void, Never>?

    func load(for track: Track?) {
        guard let track else { key = nil; state = .idle; return }
        let key = "\(track.artist)\u{1F}\(track.title)"
        guard key != self.key else { return }
        self.key = key
        task?.cancel()
        if let hit = cache[key] { state = hit; return }
        state = .loading
        task = Task { [weak self] in
            let result = await Self.fetch(track)
            guard !Task.isCancelled, let self, self.key == key else { return }
            if result != .failed { self.cache[key] = result }
            self.state = result
        }
    }

    private struct Reply: Decodable {
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    nonisolated private static func fetch(_ track: Track) async -> State {
        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [URLQueryItem(name: "track_name", value: track.title),
                            URLQueryItem(name: "artist_name", value: track.artist),
                            URLQueryItem(name: "album_name", value: track.album),
                            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))]
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [URLQueryItem(name: "track_name", value: track.title),
                             URLQueryItem(name: "artist_name", value: track.artist)]
        do {
            if let reply: Reply = try await get(exact.url!), let state = state(from: reply) { return state }
            if let replies: [Reply] = try await get(search.url!) {
                let best = replies.first { $0.syncedLyrics?.isEmpty == false } ?? replies.first
                if let best, let state = state(from: best) { return state }
            }
            return .missing
        } catch {
            trace("lyrics: %@", error.localizedDescription)
            return .failed
        }
    }

    nonisolated private static func state(from reply: Reply) -> State? {
        if reply.instrumental == true { return .instrumental }
        if let lrc = reply.syncedLyrics, case let lines = Lyrics.parse(lrc: lrc), !lines.isEmpty { return .synced(lines) }
        if let plain = reply.plainLyrics, !plain.isEmpty { return .plain(plain) }
        return nil
    }

    /// Nil on 404 (not found); throws on network trouble.
    nonisolated private static func get<T: Decodable>(_ url: URL) async throws -> T? {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("NotchNook/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Storybook type, centred, scrolling up through the song. The line being sung glows softly in the
/// middle; the lines around it are smaller, italic, and fade into the drawer.
struct LyricsCard: View {
    @ObservedObject var player: SpotifyPlayer
    @ObservedObject var lyrics: LyricsModel
    let pet: Pet

    var body: some View {
        Group {
            if player.snapshot?.track == nil {
                quiet("play something on spotify")
            } else {
                switch lyrics.state {
                case .idle, .loading: quiet("finding the words…")
                case .instrumental: quiet("instrumental, no words to this one")
                case .missing: quiet("no lyrics found for this song")
                case .failed: quiet("couldn't reach the lyrics, try again in a bit")
                case .plain(let text):
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(text)
                            .font(Storybook.font(13))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                case .synced(let lines):
                    if let snap = player.snapshot { synced(lines, snap) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { glow }
        .overlay(alignment: .bottom) {
            if let snap = player.snapshot, snap.track != nil {
                LyricsFooter(player: player, pet: pet, snapshot: snap, lines: syncedLines)
            }
        }
    }

    private var syncedLines: [LyricLine] {
        if case .synced(let lines) = lyrics.state { return lines }
        return []
    }

    /// A soft haze of the album's colour behind the line being sung.
    private var glow: some View {
        let tint = player.accent.map { Color(nsColor: $0) } ?? Ink.lilac
        return EllipticalGradient(colors: [tint.opacity(0.3), tint.opacity(0.1), .clear], center: .center,
                                  startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: 360, height: 90)
            .opacity(syncedLines.isEmpty ? 0 : 1)
            .animation(.easeInOut(duration: 0.8), value: player.accent)
            .allowsHitTesting(false)
    }

    private static let row = 24.0

    /// Every line in one column that glides up as the song moves on, the sung line held in the
    /// middle; lines further away are fainter, and the column fades out at the top and bottom.
    private func synced(_ lines: [LyricLine], _ snap: PlaybackSnapshot) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10)) { ctx in
            // A touch early, so the words land as they're sung rather than after.
            let current = Lyrics.index(at: snap.position(at: ctx.date) + 0.25, in: lines) ?? -1
            GeometryReader { geo in
                VStack(spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        let away = abs(i - current)
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(away == 0 ? Storybook.font(16) : Storybook.font(16).italic())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(.white.opacity(away == 0 ? 0.95 : max(0.12, 0.45 - Double(away - 1) * 0.12)))
                            .shadow(color: Ink.lilac.opacity(away == 0 ? 0.5 : 0), radius: 8)
                            .scaleEffect(away == 0 ? 1.1 : 0.85)
                            .blur(radius: away == 0 ? 0 : 0.3)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.row)
                    }
                }
                .offset(y: geo.size.height / 2 - Self.row * (Double(max(current, 0)) + 0.5))
                .animation(.spring(response: 0.6, dampingFraction: 0.9), value: current)
            }
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.28),
                                         .init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text)
            .font(Storybook.font(13).italic())
            .foregroundStyle(.white.opacity(0.5))
    }
}

/// Along the bottom of the lyrics: a faint copy of the waving progress bar, with the creature
/// sitting small at its start, swaying, and letting a little ♪ float up whenever a new line begins.
struct LyricsFooter: View {
    let player: SpotifyPlayer
    let pet: Pet
    let snapshot: PlaybackSnapshot
    let lines: [LyricLine]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let now = ctx.date
            let t = now.timeIntervalSinceReferenceDate
            let position = snapshot.position(at: now) + 0.25
            let progress = snapshot.progress(at: now)
            let level = pet.waveLevel(playing: snapshot.state == .playing, now: now)
            let mood = pet.mood(player: player, now: now)
            // Seconds since the current line began, for the floating note.
            let since = Lyrics.index(at: position, in: lines).map { position - lines[$0].time }
            let tint = player.accent.map { Color(nsColor: $0) } ?? Ink.lilac
            ZStack(alignment: .bottomLeading) {
                Canvas { g, size in
                    let mid = size.height / 2
                    let playhead = size.width * progress
                    var rest = Path()
                    rest.move(to: CGPoint(x: playhead, y: mid))
                    rest.addLine(to: CGPoint(x: size.width, y: mid))
                    g.stroke(rest, with: .color(.white.opacity(0.08)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    g.stroke(ProgressRow.wave(playhead: playhead, mid: mid, level: level, t: t),
                             with: .color(tint.opacity(0.45)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 10)
                .offset(y: 3)

                Canvas { g, size in
                    // A gentle side-to-side sway while the music plays.
                    let sway = sin(t * 1.8) * 1.6 * level
                    g.translateBy(x: size.width / 2 + sway, y: size.height - 2)
                    g.scaleBy(x: 0.8, y: 0.8)
                    g.rotate(by: .degrees(sway * 2))
                    PetPainter(mood: mood, lift: 0, t: t).paint(&g, center: .zero)
                }
                .frame(width: 44, height: 44)
                .offset(x: -6, y: 2)

                if let since, since >= 0, since < 1.8, snapshot.state == .playing {
                    let k = since / 1.8
                    Text("♪")
                        .font(.system(size: 10))
                        .foregroundStyle(Ink.paleBlue.opacity(0.9 * (1 - k)))
                        .offset(x: 26 + sin(k * 5) * 3, y: -36 - k * 16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
    }
}

/// The song in the corner of the lyrics tab: tiny cover, then title and artist in faded type.
struct SongLabel: View {
    @ObservedObject var player: SpotifyPlayer

    var body: some View {
        if let track = player.snapshot?.track {
            HStack(spacing: 6) {
                if let art = player.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                Text("\(track.title) · \(track.artist)")
                    .font(Storybook.font(11).italic())
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 170, alignment: .trailing)
            .opacity(0.9)
        }
    }
}

import AppKit

/// Talks to the Spotify desktop app over AppleScript. No Spotify login or API key needed.
@MainActor
final class SpotifyController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isPlaying = false
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var artwork: NSImage?
    /// Last moment music was heard; drives the sprite's bedtime.
    @Published private(set) var lastPlayingAt: Date = .distantPast

    private static let bundleID = "com.spotify.client"
    private var timer: Timer?
    private var artworkURL = ""

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func poll() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
        guard isRunning else {
            isPlaying = false
            return
        }
        let source = """
        tell application "Spotify"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "|~|" & (name of t) & "|~|" & (artist of t) & "|~|" & (artwork url of t)
        end tell
        """
        guard let out = AppleScript.run(source) else { return }
        let parts = out.components(separatedBy: "|~|")
        guard parts.count == 4 else {
            isPlaying = false
            return
        }
        isPlaying = parts[0] == "playing"
        if isPlaying { lastPlayingAt = Date() }
        if title != parts[1] { title = parts[1] }
        if artist != parts[2] { artist = parts[2] }
        if artworkURL != parts[3] {
            artworkURL = parts[3]
            loadArtwork(parts[3])
        }
    }

    private func loadArtwork(_ string: String) {
        guard let url = URL(string: string), url.scheme == "https" else {
            artwork = nil
            return
        }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            if self.artworkURL == string { self.artwork = NSImage(data: data) }
        }
    }

    private func command(_ verb: String) {
        AppleScript.run("tell application \"Spotify\" to \(verb)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.poll() }
    }

    func playPause() { command("playpause") }
    func next() { command("next track") }
    func previous() { command("previous track") }

    func open() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    /// Plays a playlist/album/track URI. Launches Spotify if needed.
    func play(uri: String) {
        let safe = uri.replacingOccurrences(of: "\"", with: "")
        if isRunning {
            command("play track \"\(safe)\"")
        } else {
            open()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                self?.command("play track \"\(safe)\"")
            }
        }
    }
}

import AppKit
import NotchNookCore

/// Talks to the Spotify desktop app over AppleScript.
///
/// No Spotify account setup needed: macOS asks once for permission
/// ("Notch Nook wants to control Spotify"). Polls about once a second; the UI
/// interpolates the progress bar in between.
@MainActor
final class SpotifyPlayer: ObservableObject {
    enum Status: Equatable {
        case notRunning
        case needsPermission
        case ready
        case failed(String)
    }

    static let bundleID = "com.spotify.client"

    @Published private(set) var status: Status = .notRunning
    @Published private(set) var snapshot: PlaybackSnapshot?
    @Published private(set) var artwork: NSImage?
    /// Soft colour picked from the album art, used for the drawer's glow.
    @Published private(set) var accent: NSColor?

    /// Last time music was heard playing; nil if not since launch. Drives the spirit's naps.
    private(set) var lastPlayingAt: Date?

    private var timer: Timer?
    private var inFlight = false
    private var artworkURL: URL?
    /// Holds an optimistic play/pause flip until Spotify reports the same state.
    private var hold = PlayStateHold()

    var isPlaying: Bool { status == .ready && snapshot?.state == .playing }

    func start() {
        refreshNow()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshNow() }
        }
    }

    var isSpotifyRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func refreshNow() {
        // Check first: any `tell application "Spotify"` would launch it.
        guard isSpotifyRunning else {
            status = .notRunning
            snapshot = nil
            return
        }
        guard !inFlight else { return }
        inFlight = true
        SpotifyScript.queue.async {
            let result = SpotifyScript.fetch()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.apply(result) }
            }
        }
    }

    // MARK: - Controls

    func playPause() {
        if var s = snapshot, s.state != .stopped {
            // Optimistic flip so the button reacts instantly.
            s.position = s.position(at: Date())
            s.sampledAt = Date()
            s.state = s.state == .playing ? .paused : .playing
            snapshot = s
            // Polls already in flight still say the old state; don't let them flip it back.
            hold.expect(s.state, until: Date().addingTimeInterval(2))
        }
        send("playpause")
    }

    /// Plays a playlist/album/track URI. Opens Spotify first if needed (the user asked for music).
    func play(uri raw: String) {
        guard let uri = SpotifyURI.sanitized(raw) else { return }
        let command = "play track \"\(uri)\""
        if isSpotifyRunning {
            send(command)
            return
        }
        openSpotify()
        // Give Spotify a moment to launch, then try a couple of times.
        for delay in [3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isSpotifyRunning, self.snapshot?.state != .playing else { return }
                    self.send(command)
                }
            }
        }
    }

    func next() { send("next track") }
    func previous() { send("previous track") }

    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func send(_ command: String) {
        guard isSpotifyRunning else { return }
        SpotifyScript.queue.async {
            SpotifyScript.run(command: command)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { self.refreshNow() }
            }
        }
    }

    // MARK: - Results

    private func apply(_ result: SpotifyScript.FetchResult) {
        inFlight = false
        switch result {
        case .ok(let snap):
            status = .ready
            if snap.state == .playing { lastPlayingAt = snap.sampledAt }
            // nil: Spotify hasn't caught up with a play/pause we just sent; keep the optimistic state.
            if let shown = hold.filter(snap, now: Date()) { snapshot = shown }
            loadArtworkIfNeeded(snap.track?.artworkURL)
        case .noPermission:
            status = .needsPermission
            snapshot = nil
        case .notRunning:
            status = .notRunning
            snapshot = nil
        case .failed(let message):
            status = .failed(message)
        }
    }

    private func loadArtworkIfNeeded(_ url: URL?) {
        guard url != artworkURL else { return }
        artworkURL = url
        guard let url else {
            artwork = nil
            accent = nil
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let image = data.flatMap(NSImage.init(data:))
            let color = image.flatMap(ArtworkColor.accent(of:))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // Ignore late arrivals for a track we've already moved past.
                    guard self.artworkURL == url else { return }
                    self.artwork = image
                    self.accent = color
                }
            }
        }.resume()
    }
}

/// The AppleScript side. Everything here runs on `queue` (NSAppleScript is not thread-safe).
enum SpotifyScript {
    static let queue = DispatchQueue(label: "notchnook.spotify", qos: .userInitiated)

    enum FetchResult {
        case ok(PlaybackSnapshot)
        case noPermission
        case notRunning
        case failed(String)
    }

    // Returns a list so numbers come back typed (no locale-dependent decimal commas).
    private static let fetchSource = """
    tell application "Spotify"
        set s to player state as string
        if s is "stopped" then return {s}
        set t to current track
        return {s, name of t, artist of t, album of t, artwork url of t, duration of t, player position}
    end tell
    """

    private static var fetchScript: NSAppleScript? = NSAppleScript(source: fetchSource)

    static func fetch() -> FetchResult {
        guard let script = fetchScript else { return .failed("Could not build AppleScript") }
        var error: NSDictionary?
        let out = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            switch code {
            case -1743: return .noPermission   // errAEEventNotPermitted
            case -600: return .notRunning      // procNotFound
            default:
                return .failed(error[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)")
            }
        }
        let now = Date()
        let state = PlayerState(rawValue: out.atIndex(1)?.stringValue ?? "") ?? .stopped
        guard state != .stopped, out.numberOfItems >= 7 else {
            return .ok(PlaybackSnapshot(state: .stopped, track: nil, position: 0, sampledAt: now))
        }
        let track = Track(
            title: out.atIndex(2)?.stringValue ?? "",
            artist: out.atIndex(3)?.stringValue ?? "",
            album: out.atIndex(4)?.stringValue ?? "",
            artworkURL: (out.atIndex(5)?.stringValue).flatMap(URL.init(string:)),
            duration: Double(out.atIndex(6)?.int32Value ?? 0) / 1000   // Spotify reports ms
        )
        let position = out.atIndex(7)?.doubleValue ?? 0                  // seconds
        return .ok(PlaybackSnapshot(state: state, track: track, position: position, sampledAt: now))
    }

    static func run(command: String) {
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Spotify\" to \(command)")?.executeAndReturnError(&error)
    }
}

enum ArtworkColor {
    /// Average colour of the image, nudged brighter and richer so it reads as a glow on black.
    static func accent(of image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let base = NSColor(
            deviceRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1
        )
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(deviceHue: h, saturation: min(s * 1.25, 0.85), brightness: max(b, 0.6), alpha: 1)
    }
}

import AppKit
import SwiftUI
import NotchNookCore

/// Sets the speed of the video in Chrome's front tab: the button toggles 4× and 1×, and hovering it
/// shows a slider for anything from 0.25× to 4× (most players' own menus stop at 2×).
/// Runs JavaScript through AppleScript, which Chrome only allows after
/// View > Developer > Allow JavaScript from Apple Events is ticked.
@MainActor
final class VideoSpeed: ObservableObject {
    /// The speed last set (1 until changed).
    @Published private(set) var rate = 1.0
    /// Pointer over the button or its slider.
    @Published var hovering = false
    var fast: Bool { rate != 1 }
    private var pending: DispatchWorkItem?
    /// A short note when it didn't work, shown for a moment.
    @Published private(set) var note: String?

    static let rate = 4.0

    /// Sets every video in the front tab to `rate`: the ones the page can reach directly (including
    /// shadow roots and same-site frames), and, through the Notch Nook Chrome extension, the ones
    /// inside players from other sites (Google Drive's). Returns "ok", "none", or "extension"
    /// when a video may be in a frame only the extension can reach and it isn't installed.
    private static func javascript(rate: Double) -> String {
        """
        (() => { const vs = [], locked = []; \
        const walk = root => { root.querySelectorAll('*').forEach(el => { \
          if (el.tagName === 'VIDEO') vs.push(el); \
          if (el.shadowRoot) walk(el.shadowRoot); \
          if (el.tagName === 'IFRAME') { let d = null; try { d = el.contentDocument; } catch (e) {} \
            if (d) walk(d); else locked.push(el); } }); }; \
        walk(document); \
        vs.forEach(v => v.playbackRate = \(rate)); \
        const helper = document.documentElement.dataset.notchNookSpeed === '1'; \
        if (helper) for (let i = 0; i < window.frames.length; i++) window.frames[i].postMessage({notchNookRate: \(rate)}, '*'); \
        if (vs.length || (helper && locked.length)) return 'ok'; \
        return locked.length ? 'extension' : 'none'; })()
        """
    }

    func toggle() { apply(fast ? 1 : Self.rate) }

    /// While the slider is dragged: show the new speed at once, send it once the hand pauses.
    func slide(to value: Double) {
        let target = PlaybackRate.snap(value)
        guard target != rate else { return }
        rate = target
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.apply(target) } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func apply(_ target: Double) {
        pending?.cancel()
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: ChromeScript.bundleID).isEmpty else {
            show("chrome isn't open"); return
        }
        let before = rate
        rate = target
        let source = """
        tell application id "\(ChromeScript.bundleID)" to execute active tab of front window javascript "\(Self.javascript(rate: target))"
        """
        SpotifyScript.queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let message = error?[NSAppleScript.errorMessage] as? String
            let reply = result?.stringValue ?? ""
            DispatchQueue.main.async {
                guard reply != "ok" else { return }
                if self.rate == target { self.rate = before }
                if let message {
                    trace("video speed: %@", message)
                    self.show(message.localizedCaseInsensitiveContains("javascript") ? "allow js in chrome" : "chrome didn't answer")
                } else {
                    trace("video speed: %@", reply)
                    self.show(reply == "extension" ? "needs the extension" : "no video here")
                }
            }
        }
    }

    private func show(_ text: String) {
        note = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.note == text { self?.note = nil }
        }
    }
}

/// A small 4× pill for the music tab's top band; hovering it slides out a speed slider.
struct VideoSpeedPill: View {
    @ObservedObject var speed: VideoSpeed

    var body: some View {
        HStack(spacing: 6) {
            if speed.hovering && speed.note == nil {
                SpeedSlider(speed: speed)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
            Button(action: speed.toggle) {
                HStack(spacing: 3) {
                    Image(systemName: "forward.fill").font(.system(size: 8, weight: .medium))
                    Text(speed.note ?? (speed.fast ? PlaybackRate.label(speed.rate) : "4×"))
                        .font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
                        .lineLimit(1).fixedSize()
                }
                .foregroundStyle(speed.fast ? Ink.line : Ink.paleBlue.opacity(speed.note == nil ? 0.6 : 0.85))
                .padding(.horizontal, 6).frame(height: 16)
                .background(Capsule().fill(speed.fast ? Ink.lilac.opacity(0.9) : Color.white.opacity(0.07)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(speed.fast ? "Back to 1× in Chrome" : "Play the video in Chrome's front tab at 4×")
        }
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.18)) { speed.hovering = inside }
        }
    }
}

/// A soft lilac track from 0.25× to 4×, with a cream knob.
struct SpeedSlider: View {
    @ObservedObject var speed: VideoSpeed
    static let width: CGFloat = 78

    var body: some View {
        let range = PlaybackRate.range
        let fraction = (speed.rate - range.lowerBound) / (range.upperBound - range.lowerBound)
        GeometryReader { geo in
            let knob = 9.0
            let usable = geo.size.width - knob
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14)).frame(height: 3)
                Capsule().fill(Ink.lilac.opacity(0.85)).frame(width: knob / 2 + usable * fraction, height: 3)
                Circle().fill(Ink.cream).frame(width: knob, height: knob)
                    .shadow(color: Ink.lilac.opacity(0.6), radius: 3)
                    .offset(x: usable * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let f = min(1, max(0, (drag.location.x - knob / 2) / usable))
                speed.slide(to: range.lowerBound + f * (range.upperBound - range.lowerBound))
            })
        }
        .frame(width: Self.width, height: 16)
        .help("Drag to set the video's speed (0.25× to 4×)")
    }
}

import AppKit
import SwiftUI

/// Plays the video in Chrome's front tab at 4× (YouTube's own menu stops at 2×), and back to 1×.
/// Runs JavaScript through AppleScript, which Chrome only allows after
/// View > Developer > Allow JavaScript from Apple Events is ticked.
@MainActor
final class VideoSpeed: ObservableObject {
    /// True after a video was set to 4×.
    @Published private(set) var fast = false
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

    func toggle() {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: ChromeScript.bundleID).isEmpty else {
            show("chrome isn't open"); return
        }
        let target = fast ? 1.0 : Self.rate
        let source = """
        tell application id "\(ChromeScript.bundleID)" to execute active tab of front window javascript "\(Self.javascript(rate: target))"
        """
        SpotifyScript.queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let message = error?[NSAppleScript.errorMessage] as? String
            let reply = result?.stringValue ?? ""
            DispatchQueue.main.async {
                if let message {
                    trace("video speed: %@", message)
                    self.show(message.localizedCaseInsensitiveContains("javascript") ? "allow js in chrome" : "chrome didn't answer")
                } else if reply == "ok" {
                    self.fast = target >= Self.rate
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

/// A small 4× pill for the music tab's top band.
struct VideoSpeedPill: View {
    @ObservedObject var speed: VideoSpeed

    var body: some View {
        Button(action: speed.toggle) {
            HStack(spacing: 3) {
                Image(systemName: "forward.fill").font(.system(size: 8, weight: .medium))
                Text(speed.note ?? "4×").font(.system(size: 10, weight: .medium, design: .rounded))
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
}

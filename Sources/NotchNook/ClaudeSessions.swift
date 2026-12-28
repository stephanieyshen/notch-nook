import AppKit
import ApplicationServices
import Darwin
import SwiftUI
import NotchNookCore

/// One Claude Code session, as the Claude tab lists it.
struct ClaudeSession: Identifiable, Equatable {
    let id: String
    let folder: String
    let state: ClaudeSessions.State
    /// When it went into this state.
    let since: Date
    let pid: pid_t?
    /// The window it runs in and that window's desktop, once they can be told.
    var window: OverviewWindow?
    var desktop: String?
}

/// Watches the files a hook keeps in ~/.notch-nook/sessions (one per Claude Code session) and
/// works out which window each session is in. Files are read once a second off the main thread;
/// windows are matched every two seconds while there are sessions.
///
/// A session's window is one owned by an app the claude process descends from (VS Code, a
/// terminal, the desktop app). When that app has several windows, the one whose title names the
/// project folder. Titles come from Accessibility, which only lists windows on the desktop
/// you're on, so they're remembered as you move around.
@MainActor
final class ClaudeWatcher: ObservableObject {
    @Published private(set) var sessions: [ClaudeSession] = []
    var needsYou: Bool { sessions.contains { $0.state.needsYou } }

    /// Reads the desktops and their windows (the overview's reader, with your names on them).
    var readSpaces: (() -> [OverviewSpace])?

    nonisolated private static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".notch-nook/sessions")
    nonisolated private static let queue = DispatchQueue(label: "NotchNook.claude", qos: .utility)
    private var fileTimer: DispatchSourceTimer?
    private var windowTimer: Timer?
    private var read: [ClaudeSession] = []
    /// Window and desktop by session id, from the last match.
    private var places: [String: (window: OverviewWindow, desktop: String)] = [:]
    private var matching = false
    private let titles = TitleCache()

    func start() {
        let t = DispatchSource.makeTimerSource(queue: Self.queue)
        t.schedule(deadline: .now(), repeating: 1)
        t.setEventHandler { [weak self] in
            let found = Self.readFiles()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.read != found else { return }
                    self.read = found
                    self.publish()
                    self.matchWindows()
                }
            }
        }
        t.resume()
        fileTimer = t
        windowTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.matchWindows() }
        }
    }

    private func publish() {
        let placed = read.map { s -> ClaudeSession in
            var s = s
            s.window = places[s.id]?.window
            s.desktop = places[s.id]?.desktop
            return s
        }
        let sorted = ClaudeSessions.inOrder(placed, state: \.state, since: \.since, folder: \.folder)
        if sorted != sessions { sessions = sorted }
    }

    nonisolated private static func readFiles() -> [ClaudeSession] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let now = Date()
        return files.compactMap { url -> ClaudeSession? in
            let name = url.lastPathComponent
            guard !name.contains("."),   // half-written temp files
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  let record = ClaudeSessions.parse(text),
                  let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            if let pid = record.pid {
                // The window was closed without a goodbye: forget the session.
                if kill(pid, 0) != 0 && errno == ESRCH { try? fm.removeItem(at: url); return nil }
            } else if now.timeIntervalSince(date) > ClaudeSessions.staleAfter {
                return nil
            }
            return ClaudeSession(id: name, folder: record.folder, state: record.state, since: date, pid: record.pid)
        }
    }

    // MARK: Windows

    private func matchWindows() {
        guard !matching, !read.isEmpty, let readSpaces else { return }
        let spaces = readSpaces()
        let windows = spaces.flatMap(\.windows)
        let desktops = Dictionary(spaces.flatMap { s in s.windows.map { ($0.id, s.name) } }, uniquingKeysWith: { a, _ in a })
        let wanted = read.map { (id: $0.id, folder: $0.folder, pid: $0.pid) }
        let titles = titles
        let remembered = remembered
        matching = true
        Self.queue.async {
            var found: [String: OverviewWindow] = [:]
            var notes: [String] = []
            for s in wanted {
                guard let pid = s.pid else { continue }
                let family = Self.ancestors(of: pid)
                let candidates = windows.filter { family.contains($0.pid) }
                if candidates.count > 1 {
                    for app in Set(candidates.map(\.pid)) { titles.refresh(pid: app) }
                }
                let pick = ClaudeSessions.window(for: s.folder, among: candidates.map { (id: $0.id, title: titles.title(of: $0.id)) })
                    // No title to go by (its desktop hasn't been visited since launch): where it was last time.
                    ?? remembered[s.id].flatMap { id in candidates.first { $0.id == id }?.id }
                if let pick, let window = candidates.first(where: { $0.id == pick }) { found[s.id] = window }
                notes.append("\(s.folder): \(candidates.count) windows, \(candidates.filter { titles.title(of: $0.id) != nil }.count) titled, picked \(pick.map(String.init) ?? "none")")
            }
            titles.keep(Set(windows.map(\.id)))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.matching = false
                    let places = found.mapValues { (window: $0, desktop: desktops[$0.id] ?? "") }
                    let summary = notes.joined(separator: "; ")
                    if summary != self.lastSummary {
                        self.lastSummary = summary
                        trace("claude: %@ (accessibility %@)", summary, AXIsProcessTrusted() ? "on" : "off")
                    }
                    self.places = places
                    let live = Set(self.read.map(\.id))
                    let before = self.remembered
                    let after = before.filter { live.contains($0.key) }.merging(found.mapValues(\.id)) { _, new in new }
                    if after != before { self.remembered = after }
                    self.publish()
                }
            }
        }
    }

    private var lastSummary = ""

    /// Each session's window id from the last match, kept across relaunches (ids last as long as
    /// the window does), for windows whose titles can't be read yet.
    private var remembered: [String: CGWindowID] {
        get { (UserDefaults.standard.dictionary(forKey: "claude.windows") as? [String: Int] ?? [:]).mapValues { CGWindowID($0) } }
        set { UserDefaults.standard.set(newValue.mapValues { Int($0) }, forKey: "claude.windows") }
    }

    /// A process and everything above it (its app's main process among them).
    nonisolated private static func ancestors(of pid: pid_t) -> Set<pid_t> {
        var family: Set<pid_t> = []
        var p = pid
        while p > 1, !family.contains(p) {
            family.insert(p)
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &info, size) == size else { break }
            p = pid_t(info.pbi_ppid)
        }
        return family
    }
}

/// Window titles read over Accessibility, kept by window id. Used on `ClaudeWatcher.queue` only.
private final class TitleCache: @unchecked Sendable {
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow = dlsym(dlopen(nil, RTLD_NOW), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: GetWindow.self) }
    private var titles: [CGWindowID: String] = [:]

    func title(of id: CGWindowID) -> String? { titles[id] }

    func keep(_ ids: Set<CGWindowID>) { titles = titles.filter { ids.contains($0.key) } }

    /// Reads the titles of the app's windows that Accessibility lists right now.
    func refresh(pid: pid_t) {
        guard AXIsProcessTrusted(), let getWindow = Self.getWindow else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)   // a busy app shouldn't hold the queue up
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return }
        for w in windows {
            var id: CGWindowID = 0
            var title: CFTypeRef?
            guard getWindow(w, &id) == .success,
                  AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &title) == .success,
                  let text = title as? String, !text.isEmpty else { continue }
            titles[id] = text
        }
    }
}

// MARK: - The tab

struct ClaudeCard: View {
    @ObservedObject var claude: ClaudeWatcher
    let jump: (OverviewWindow) -> Void

    var body: some View {
        if claude.sessions.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sparkle")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Ink.paleBlue.opacity(0.8))
                Text("no Claude sessions yet")
                    .font(Storybook.font(13))
                    .foregroundStyle(.white.opacity(0.8))
                Text("they show up here after their first prompt")
                    .font(Storybook.font(11).italic())
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 1) {
                    ForEach(claude.sessions) { session in
                        ClaudeRow(session: session, jump: jump)
                    }
                }
            }
        }
    }
}

struct ClaudeRow: View {
    let session: ClaudeSession
    let jump: (OverviewWindow) -> Void

    var body: some View {
        let needsYou = session.state.needsYou
        Button { if let window = session.window { jump(window) } } label: {
            HStack(spacing: 7) {
                SessionMark(state: session.state)
                Text(session.folder)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(needsYou ? 0.94 : 0.5))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if needsYou {
                    // How long it has been waiting.
                    TimelineView(.periodic(from: .now, by: 20)) { ctx in
                        Text(ClaudeSessions.age(ctx.date.timeIntervalSince(session.since)))
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(tint.opacity(0.75))
                    }
                }
                Text(session.desktop ?? "")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Ink.paleBlue.opacity(needsYou ? 0.7 : 0.4))
                    .lineLimit(1)
            }
            .padding(.leading, 4)
            .padding(.trailing, 8)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 7).fill(tint.opacity(needsYou ? 0.13 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint)
    }

    private var tint: Color { session.state == .asking ? Ink.blush : Ink.lilac }

    private var hint: String {
        let what = switch session.state {
        case .asking: "Waiting for your answer"
        case .done: "Finished"
        case .working: "Working"
        }
        return session.window == nil ? what : what + " · click to go to its window"
    }
}

/// What a session is up to, without words: a faint breathing mote while it works; the creature
/// comes and sits by the name when it has finished, and hops when it's stuck on a question.
struct SessionMark: View {
    let state: ClaudeSessions.State
    static let size = CGSize(width: 20, height: 20)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / (state == .working ? 12 : 30))) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                switch state {
                case .working:
                    let glow = 0.3 + 0.2 * sin(t * 1.8)
                    let r = 2.2 + 0.4 * sin(t * 1.8)
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: r * 2, height: r * 2)),
                             with: .color(Ink.paleBlue.opacity(glow)))
                case .done, .asking:
                    // Two quick hops, then a rest, while it wants an answer.
                    let phase = t.truncatingRemainder(dividingBy: 1.6)
                    let hop = state == .asking && phase < 0.8 ? abs(sin(phase / 0.4 * .pi)) * 3 : 0
                    ctx.translateBy(x: size.width / 2, y: size.height - 1)
                    ctx.scaleBy(x: 0.82, y: 0.82)
                    PetPainter(mood: state == .asking ? .happy : .idle, lift: hop, t: t)
                        .paint(&ctx, center: .zero)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

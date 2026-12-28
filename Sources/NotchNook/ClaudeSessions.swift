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
                    self.publish()
                }
            }
        }
    }

    private var lastSummary = ""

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
        Button { if let window = session.window { jump(window) } } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(color.opacity(session.state == .working ? 0.45 : 1))
                    .frame(width: 6, height: 6)
                Text(session.folder)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(session.state == .working ? 0.6 : 0.92))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 20)) { ctx in
                    Text(status(at: ctx.date))
                        .font(Storybook.font(11).italic())
                        .foregroundStyle(color.opacity(session.state == .working ? 0.6 : 1))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(session.desktop ?? "")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Ink.paleBlue.opacity(0.6))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(session.state.needsYou ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(session.window == nil ? "Haven't found its window yet" : "Go to its window")
    }

    private var color: Color {
        switch session.state {
        case .asking: Ink.blush
        case .done: Ink.lilac
        case .working: Ink.paleBlue
        }
    }

    private func status(at now: Date) -> String {
        let age = ClaudeSessions.age(now.timeIntervalSince(session.since))
        switch session.state {
        case .asking: return "needs your answer · \(age)"
        case .done: return "your turn · \(age)"
        case .working: return "working"
        }
    }
}

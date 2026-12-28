import Foundation

/// Claude Code sessions, from the files a hook keeps in ~/.notch-nook/sessions (one per
/// session: its state, its folder, and the claude process's pid, a line each).
public enum ClaudeSessions {
    public enum State: String, Equatable, Sendable {
        /// Stopped on a permission prompt or a question.
        case asking
        /// Finished its turn; it's yours now.
        case done
        case working

        public var needsYou: Bool { self != .working }
        /// Sessions that need you come first, the ones blocked on an answer before the finished ones.
        var rank: Int { self == .asking ? 0 : self == .done ? 1 : 2 }
    }

    public struct Record: Equatable, Sendable {
        public let state: State
        /// The project folder as a window title shows it: "/Users/me/code/notch-nook" -> "notch-nook".
        public let folder: String
        public let pid: Int32?
        public init(state: State, folder: String, pid: Int32?) {
            self.state = state; self.folder = folder; self.pid = pid
        }
    }

    /// Files without a pid can't be checked against a live process; past this age they're leftovers.
    public static let staleAfter: TimeInterval = 6 * 3600

    public static func parse(_ contents: String) -> Record? {
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.first, let state = State(rawValue: first) else { return nil }
        let path = lines.count > 1 ? lines[1] : ""
        let name = path.split(separator: "/").last.map(String.init) ?? ""
        let pid = lines.count > 2 ? Int32(lines[2]).flatMap { $0 > 0 ? $0 : nil } : nil
        return Record(state: state, folder: name.isEmpty ? "somewhere" : name, pid: pid)
    }

    /// Order for the list: needing you first (longest wait at the top), then the working ones by name.
    public static func inOrder<T>(_ items: [T], state: (T) -> State, since: (T) -> Date, folder: (T) -> String) -> [T] {
        items.sorted { a, b in
            let ra = state(a).rank, rb = state(b).rank
            if ra != rb { return ra < rb }
            if state(a).needsYou, since(a) != since(b) { return since(a) < since(b) }
            return folder(a).localizedCaseInsensitiveCompare(folder(b)) == .orderedAscending
        }
    }

    /// Which of an app's windows holds a project. Editors and terminals put the folder in the
    /// title ("README.md — notch-nook"); an app with one window needs no title at all.
    public static func window(for folder: String, among candidates: [(id: UInt32, title: String?)]) -> UInt32? {
        if candidates.count == 1 { return candidates[0].id }
        let name = folder.lowercased()
        let titled = candidates.compactMap { c in c.title.map { (id: c.id, title: $0.lowercased()) } }
        // The folder as the last word of the title first, so "nook" doesn't take "notch-nook"'s window.
        let exact = titled.first { $0.title == name || $0.title.hasSuffix(" " + name) }
        return (exact ?? titled.first { $0.title.contains(name) })?.id
    }

    /// How long a session has been in its state: "now", "4m", "2h".
    public static func age(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds)) / 60
        if minutes < 1 { return "now" }
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }
}

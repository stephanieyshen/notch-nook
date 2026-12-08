/// Grouping windows into desktops for the overview, and stepping between desktops.
public enum Desktops {
    public struct Space: Equatable {
        public let id: Int
        public let isFullScreen: Bool
        public init(id: Int, isFullScreen: Bool) { self.id = id; self.isFullScreen = isFullScreen }
    }

    /// "Desktop 1", "Desktop 2"... for ordinary desktops; full-screen spaces take their app's name.
    public static func names(for spaces: [Space], fullScreenApp: (Int) -> String?) -> [String] {
        var desktop = 0
        return spaces.map { space in
            if space.isFullScreen { return fullScreenApp(space.id) ?? "Full screen" }
            desktop += 1
            return "Desktop \(desktop)"
        }
    }

    /// How many ⌃→ (positive) or ⌃← (negative) presses move from one space to another.
    public static func steps(from current: Int, to target: Int, in order: [Int]) -> Int? {
        guard let a = order.firstIndex(of: current), let b = order.firstIndex(of: target) else { return nil }
        return b - a
    }

    /// Matches browser windows (from AppleScript) to on-screen windows by their frames, falling back to
    /// titles. Returns, for each browser window, the index of the screen window it is, if any.
    public static func match(browser: [(frame: [Int], title: String)],
                             screen: [(frame: [Int], title: String?)]) -> [Int?] {
        var taken = Set<Int>()
        return browser.map { b in
            let candidates = screen.indices.filter { !taken.contains($0) && screen[$0].frame == b.frame }
            let pick = candidates.first { screen[$0].title == b.title } ?? candidates.first
                ?? screen.indices.first { !taken.contains($0) && screen[$0].title == b.title }
            if let pick { taken.insert(pick) }
            return pick
        }
    }
}

/// The overview's own arrangement of desktops: an order you drag into, kept by each desktop's
/// stable id, and names you give them. (macOS's own desktop order can't be changed from outside.)
public enum DesktopArrangement {
    /// The ids in the saved order; desktops not in it yet keep their place after the one
    /// before them, so a new desktop shows up where Mission Control put it.
    public static func arrange(_ ids: [String], saved: [String]) -> [String] {
        var result = saved.filter(ids.contains)
        for (i, id) in ids.enumerated() where !result.contains(id) {
            let before = ids[..<i].last(where: result.contains)
            let at = before.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(id, at: at)
        }
        return result
    }

    /// Moves `id` to where `target` is (dragging onto a card takes its place).
    public static func move(_ id: String, onto target: String, in order: [String]) -> [String] {
        guard id != target, let from = order.firstIndex(of: id), let to = order.firstIndex(of: target) else { return order }
        var result = order
        result.remove(at: from)
        result.insert(id, at: to)
        return result
    }

    /// A name typed in, or nil to go back to the usual one (blank, or the same as it).
    public static func customName(_ typed: String, usual: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == usual ? nil : String(name.prefix(40))
    }
}

/// Changing which window is in front of which, by raising windows one at a time.
public enum WindowLayering {
    /// Dropping `moved` onto `target` puts it at the target's place in the front-to-back order.
    /// Returns the new order and the windows to raise, in turn, to get there: the moved window
    /// first, then each window that should stay above it, from the back forward.
    public static func plan<T: Equatable>(moving moved: T, onto target: T, in order: [T]) -> (order: [T], raises: [T])? {
        guard moved != target, let from = order.firstIndex(of: moved), let to = order.firstIndex(of: target) else { return nil }
        var result = order
        result.remove(at: from)
        result.insert(moved, at: to)
        return (result, [moved] + result[..<to].reversed())
    }
}

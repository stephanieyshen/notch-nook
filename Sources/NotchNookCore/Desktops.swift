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

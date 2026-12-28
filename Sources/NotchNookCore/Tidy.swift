import Foundation

/// Tidying up from the overview: tabs open more than once, and windows left unused.
public enum Tidy {
    /// A tab's address for comparing: without its #fragment or a trailing slash.
    public static func key(forURL url: String) -> String {
        var key = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        while key.hasSuffix("/") { key.removeLast() }
        return key.lowercased()
    }

    /// Positions of the tabs that repeat another one. Of each set of the same page, one stays:
    /// the first that's the active tab of its window, or else the first.
    public static func duplicates(_ tabs: [(url: String, isActive: Bool)]) -> [Int] {
        var groups: [String: [Int]] = [:]
        for (i, tab) in tabs.enumerated() {
            let key = key(forURL: tab.url)
            if !key.isEmpty { groups[key, default: []].append(i) }
        }
        return groups.values.flatMap { group -> [Int] in
            let kept = group.first { tabs[$0].isActive } ?? group[0]
            return group.filter { $0 != kept }
        }.sorted()
    }

    /// Windows untouched for less than this aren't called out.
    public static let idleAfter: TimeInterval = 30 * 60

    /// How long a window has gone unused, once that's long enough to mention: "45m", "3h", "2d".
    public static func idleLabel(_ seconds: TimeInterval) -> String? {
        guard seconds >= idleAfter else { return nil }
        let minutes = Int(seconds) / 60
        if minutes < 60 { return "\(minutes)m" }
        return minutes < 48 * 60 ? "\(minutes / 60)h" : "\(minutes / 1440)d"
    }
}

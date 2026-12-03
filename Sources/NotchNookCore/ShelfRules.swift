/// Which new files land on the shelf, and keeping the shelf in order.
public enum ShelfRules {
    /// Extensions browsers use while a download is still in progress.
    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload"]

    /// Whether a newly appeared file should be pinned.
    /// - `screenshotsOnly`: the folder also holds other things (e.g. the Desktop), so only
    ///   take files named like macOS screenshots and screen recordings.
    public static func shouldPin(name: String, screenshotsOnly: Bool) -> Bool {
        guard !name.hasPrefix("."), !name.hasPrefix("~$") else { return false }   // hidden / temp files
        let ext = name.split(separator: ".").count > 1 ? String(name.split(separator: ".").last!).lowercased() : ""
        guard !partialExtensions.contains(ext) else { return false }
        if screenshotsOnly {
            return ["Screenshot", "Screen Shot", "Screen Recording"].contains { name.hasPrefix($0) }
        }
        return true
    }

    /// Newest first, no duplicates, at most `limit`.
    public static func adding(_ new: [String], to existing: [String], limit: Int) -> [String] {
        var result: [String] = []
        for path in new.reversed() + existing where !result.contains(path) {
            result.append(path)
        }
        return Array(result.prefix(limit))
    }
}

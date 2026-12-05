import Foundation

/// One thing that was copied.
public struct Clip: Codable, Equatable, Sendable {
    public var text: String
    public var copiedAt: Date

    public init(text: String, copiedAt: Date) {
        self.text = text
        self.copiedAt = copiedAt
    }
}

/// The recent-copies list: newest first, no repeats, no blank entries.
public enum ClipHistory {
    /// Copying something already in the list moves it back to the top.
    public static func adding(_ text: String, at date: Date, to clips: [Clip], limit: Int = 20) -> [Clip] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return clips }
        var out = clips.filter { $0.text != text }
        out.insert(Clip(text: text, copiedAt: date), at: 0)
        return Array(out.prefix(limit))
    }

    /// One line for display: runs of whitespace and newlines become single spaces, cut to `max`.
    public static func preview(_ text: String, max: Int = 120) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > max ? String(line.prefix(max - 1)) + "…" : line
    }
}

/// Type-to-filter for the overview.
public enum SearchMatch {
    /// True when every word of `query` appears somewhere in `fields`, ignoring case and accents.
    /// An empty query matches everything.
    public static func matches(_ query: String, in fields: [String]) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = fields.joined(separator: " ")
        return words.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

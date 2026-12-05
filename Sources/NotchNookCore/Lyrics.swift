import Foundation

public struct LyricLine: Equatable, Sendable {
    public let time: TimeInterval
    public let text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

/// Time-synced lyrics in LRC form ("[01:02.50] words"), as served by lrclib.net.
public enum Lyrics {
    /// Lines in time order. A line can carry several time tags; tags that aren't times
    /// ([ar:Artist], [offset:...]) are skipped.
    public static func parse(lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                if let t = time(rest[rest.index(after: rest.startIndex)..<close]) { times.append(t) }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            out += times.map { LyricLine(time: $0, text: text) }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// "mm:ss", "mm:ss.xx" or "mm:ss:xx" to seconds.
    static func time(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Double(parts[0]) else { return nil }
        let seconds = parts[1].replacingOccurrences(of: ":", with: ".")
        guard let s = Double(seconds) else { return nil }
        return minutes * 60 + s
    }

    /// The line being sung at `position`: the last one that has started. Nil before the first.
    public static func index(at position: TimeInterval, in lines: [LyricLine]) -> Int? {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }
}

/// Video playback speeds for the speed slider.
public enum PlaybackRate {
    public static let range: ClosedRange<Double> = 0.25...4

    /// Rounds to the nearest quarter and keeps it in range.
    public static func snap(_ rate: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, (rate * 4).rounded() / 4))
    }

    /// "1×", "1.5×", "0.25×".
    public static func label(_ rate: Double) -> String {
        var s = String(format: "%.2f", rate)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s + "×"
    }
}

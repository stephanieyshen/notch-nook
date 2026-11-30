import Foundation

/// How far the focus plant has grown.
public enum PlantStage: Int, Comparable, CaseIterable, Sendable {
    case seed, sprout, leafy, bud, bloom

    public static func < (a: PlantStage, b: PlantStage) -> Bool { a.rawValue < b.rawValue }

    public init(progress: Double) {
        switch progress {
        case 1...: self = .bloom
        case 0.8...: self = .bud
        case 0.45...: self = .leafy
        case 0.12...: self = .sprout
        default: self = .seed
        }
    }
}

/// One focus session. A plant grows while it runs and blooms when it's done.
public struct FocusSession: Codable, Equatable, Sendable {
    public var startedAt: Date
    /// Seconds.
    public var duration: TimeInterval

    public init(startedAt: Date, duration: TimeInterval) {
        self.startedAt = startedAt
        self.duration = max(1, duration)
    }

    public func elapsed(at date: Date) -> TimeInterval {
        min(duration, max(0, date.timeIntervalSince(startedAt)))
    }

    public func remaining(at date: Date) -> TimeInterval { duration - elapsed(at: date) }

    /// 0...1
    public func progress(at date: Date) -> Double { elapsed(at: date) / duration }

    public func isComplete(at date: Date) -> Bool { remaining(at: date) <= 0 }

    public func stage(at date: Date) -> PlantStage { PlantStage(progress: progress(at: date)) }
}

/// Focus sessions finished on each day, keyed "yyyy-MM-dd".
public struct BloomLog: Codable, Equatable, Sendable {
    public private(set) var counts: [String: Int] = [:]

    public init() {}

    public func count(on date: Date, calendar: Calendar = .current) -> Int {
        counts[DayKey.string(for: date, calendar: calendar)] ?? 0
    }

    public mutating func record(on date: Date, calendar: Calendar = .current) {
        counts[DayKey.string(for: date, calendar: calendar), default: 0] += 1
        // Keep the file small: drop anything older than ~2 months.
        if counts.count > 62 {
            for key in counts.keys.sorted().prefix(counts.count - 62) { counts[key] = nil }
        }
    }
}

public enum DayKey {
    /// "2026-11-30" in the given calendar's time zone.
    public static func string(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

import Foundation

/// Turning what you type into an end time, and the countdown into text.
public enum Countdown {
    /// When the timer should go off, from text like "25" (minutes), "45m", "5 min", "1h", "1h30",
    /// "1 hour 30 minutes", "90s", "in 10", "3pm", "3:15pm", "15:30" or "at 4" (the next time the
    /// clock reads that). Nil if unreadable.
    public static func endDate(from text: String, now: Date, calendar: Calendar = .current) -> Date? {
        var s = text.lowercased()
            .replacingOccurrences(of: "a.m.", with: "am").replacingOccurrences(of: "p.m.", with: "pm")
            .replacingOccurrences(of: " ", with: "")
        var isClock = false
        if s.hasPrefix("in") { s.removeFirst(2) }
        else if s.hasPrefix("at") { s.removeFirst(2); isClock = true }
        guard !s.isEmpty else { return nil }
        if isClock || s.contains(":") || s.hasSuffix("am") || s.hasSuffix("pm") {
            return clockTime(s, now: now, calendar: calendar)
        }
        for (words, unit) in [(["hours", "hour", "hrs", "hr"], "h"),
                              (["minutes", "minute", "mins", "min"], "m"),
                              (["seconds", "second", "secs", "sec"], "s")] {
            for w in words { s = s.replacingOccurrences(of: w, with: unit) }
        }
        return duration(s).map { now.addingTimeInterval($0) }
    }

    /// "1h30" -> 5400, "45m" -> 2700, "25" -> 1500, "90s" -> 90.
    static func duration(_ s: String) -> TimeInterval? {
        if let minutes = Double(s) { return minutes > 0 ? minutes * 60 : nil }
        var total: TimeInterval = 0
        var number = ""
        var sawUnit = false
        for ch in s {
            if ch.isNumber || ch == "." { number.append(ch); continue }
            guard let value = Double(number) else { return nil }
            switch ch {
            case "h": total += value * 3600
            case "m": total += value * 60
            case "s": total += value
            default: return nil
            }
            number = ""
            sawUnit = true
        }
        if !number.isEmpty {
            // "1h30": a trailing number after hours means minutes.
            guard sawUnit, let value = Double(number) else { return nil }
            total += value * 60
        }
        return total > 0 ? total : nil
    }

    private static func clockTime(_ s: String, now: Date, calendar: Calendar) -> Date? {
        var body = s
        var meridiem: String?
        for suffix in ["am", "pm"] where body.hasSuffix(suffix) {
            meridiem = suffix
            body.removeLast(2)
        }
        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let h = Int(parts[0]),
              let m = parts.count == 2 ? Int(parts[1]) : 0, (0..<60).contains(m) else { return nil }
        let hours: [Int]
        switch meridiem {
        case "am": guard (1...12).contains(h) else { return nil }; hours = [h % 12]
        case "pm": guard (1...12).contains(h) else { return nil }; hours = [h % 12 + 12]
        default:
            guard (0..<24).contains(h) else { return nil }
            // "3:15" with no am/pm: whichever 3:15 comes next.
            hours = (1...12).contains(h) ? [h % 12, h % 12 + 12] : [h]
        }
        let dates: [Date] = hours.compactMap { hour in
            var parts = calendar.dateComponents([.year, .month, .day], from: now)
            parts.hour = hour
            parts.minute = m
            guard var date = calendar.date(from: parts) else { return nil }
            if date <= now { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
            return date
        }
        return dates.min()
    }

    /// "4:05", "12:00", "1:02:03". Rounds up so it reads 0:00 only when time's up.
    public static func clock(_ remaining: TimeInterval) -> String {
        let total = max(0, Int(remaining.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, sec = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Compact form for beside the notch: "45s", "12m", "1h 5m".
    public static func short(_ remaining: TimeInterval) -> String {
        let total = max(0, Int(remaining.rounded(.up)))
        if total < 60 { return "\(total)s" }
        let minutes = (total + 59) / 60
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

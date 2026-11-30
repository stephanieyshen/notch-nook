import Foundation

/// A line for the day: a gentle quote, unless you've written your own.
public enum DailyNote {
    /// Original lines, written for this app.
    public static let quotes = [
        "Small steps still leave footprints.",
        "The kettle's on. The day can wait a minute.",
        "Rain is just the sky taking its time.",
        "Be gentle with the parts of you still growing.",
        "Notice one beautiful, ordinary thing today.",
        "Even the moon has slow nights.",
        "You don't have to bloom all at once.",
        "Leave a little room in the day for wandering.",
        "Tidy one corner. Let that be enough.",
        "Every forest started as a stubborn acorn.",
        "Warm tea, soft light, one good thing at a time.",
        "Clouds move on. So will this.",
        "Make something small, and make it well.",
        "Rest is part of the work.",
        "Follow the curious path today.",
        "The wind never hurries, and it gets everywhere.",
        "Write it down before it flutters away.",
        "Kindness is a quiet kind of magic.",
        "Let the morning be unfinished.",
        "Look up. Someone painted the sky for you.",
        "Old trees remember every rain.",
        "Wave at the clouds. Some of them wave back.",
        "Plant one seed today and forget about it.",
        "There's a spirit in the long grass, keeping you company.",
    ]

    /// Same quote all day, a different one tomorrow.
    public static func quote(for date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return quotes[day % quotes.count]
    }

    /// UserDefaults key for the note written on `date`.
    public static func storageKey(for date: Date, calendar: Calendar = .current) -> String {
        "note-" + DayKey.string(for: date, calendar: calendar)
    }

    /// Trims, and caps the length so it fits on the little card.
    public static func clean(_ text: String) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(oneLine.prefix(maxLength))
    }

    public static let maxLength = 90
}

import Foundation

/// A handwritten line for the day: a gentle quote, or a note you write yourself.
@MainActor
final class DailyNoteStore: ObservableObject {
    @Published var customNote: String = ""

    private static let quotes = [
        "Small steps still leave footprints.",
        "The kettle's on. The day can wait a minute.",
        "Rain is just the sky taking its time.",
        "Be gentle with the parts of you still growing.",
        "Notice one beautiful, ordinary thing today.",
        "Even the moon has slow nights.",
        "You don't have to bloom all at once.",
        "Leave a little room in the day for wandering.",
        "Tidy one corner. Let that be enough.",
        "Every forest started as a stubborn seed.",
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
    ]

    private var key: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "note-" + f.string(from: Date())
    }

    init() { customNote = UserDefaults.standard.string(forKey: key) ?? "" }

    var quoteOfTheDay: String {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return Self.quotes[day % Self.quotes.count]
    }

    var text: String { customNote.isEmpty ? quoteOfTheDay : customNote }

    func save(_ text: String) {
        customNote = text.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(customNote, forKey: key)
    }
}

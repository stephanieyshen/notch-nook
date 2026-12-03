import AppKit
import NotchNookCore

/// One task with a countdown. While it runs, its time sits beside the notch; when it ends,
/// it glows (silently) until you dismiss or snooze it. Survives app restarts.
@MainActor
final class FocusTimer: ObservableObject {
    // What's being typed in the timer tab.
    @Published var draftTask = ""
    @Published var draftWhen = ""
    @Published var draftInvalid = false

    @Published private(set) var task: String?
    @Published private(set) var startedAt: Date?
    @Published private(set) var endsAt: Date?
    @Published private(set) var isRinging = false

    var isActive: Bool { endsAt != nil }
    /// When the pets on the countdown were last clicked (they hop). The view redraws every frame anyway.
    private(set) var pokedAt: Date?

    func poke() { pokedAt = Date() }

    private var ticker: Timer?

    init() {
        load()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    /// Starts from the drafts. An empty "when" means 25 minutes.
    func startFromDraft() { start(when: draftWhen.isEmpty ? "25m" : draftWhen) }

    func start(when text: String) {
        guard let end = Countdown.endDate(from: text, now: Date()) else {
            trace("timer: couldn't read '%@'", text)
            draftInvalid = true
            return
        }
        trace("timer: started '%@' until %@", draftTask, end.description)
        let name = draftTask.trimmingCharacters(in: .whitespaces)
        task = name.isEmpty ? nil : name
        startedAt = Date()
        endsAt = end
        isRinging = false
        draftTask = ""
        draftWhen = ""
        draftInvalid = false
        save()
    }

    /// +5 minutes, or a 5-minute snooze while ringing.
    func addFiveMinutes() {
        guard let endsAt else { return }
        let base = isRinging ? Date() : endsAt
        self.endsAt = base.addingTimeInterval(300)
        if isRinging { startedAt = Date() }
        isRinging = false
        save()
    }

    func clear() {
        task = nil
        startedAt = nil
        endsAt = nil
        isRinging = false
        save()
    }

    private func tick() {
        guard let endsAt else { return }
        let now = Date()
        if !isRinging && now >= endsAt { isRinging = true }
    }

    // MARK: Persistence

    private let defaults = UserDefaults.standard

    private func save() {
        defaults.set(task, forKey: "timer.task")
        defaults.set(startedAt, forKey: "timer.startedAt")
        defaults.set(endsAt, forKey: "timer.endsAt")
    }

    private func load() {
        task = defaults.string(forKey: "timer.task")
        startedAt = defaults.object(forKey: "timer.startedAt") as? Date
        endsAt = defaults.object(forKey: "timer.endsAt") as? Date
        if let endsAt, Date() >= endsAt { isRinging = true }
    }
}

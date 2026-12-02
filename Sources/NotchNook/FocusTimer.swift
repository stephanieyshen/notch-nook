import AppKit
import NotchNookCore

/// One task with a countdown. While it runs, its time sits beside the notch; when it ends,
/// it chimes and glows until you dismiss or snooze it. Survives app restarts.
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

    private static let chimeEvery: TimeInterval = 4
    private static let chimeFor: TimeInterval = 60   // then it just glows
    private var ticker: Timer?
    private var lastChime: Date?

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
        if !isRinging && now >= endsAt {
            isRinging = true
            lastChime = nil
        }
        if isRinging, now.timeIntervalSince(endsAt) < Self.chimeFor,
           lastChime.map({ now.timeIntervalSince($0) >= Self.chimeEvery }) ?? true {
            lastChime = now
            NSSound(named: "Glass")?.play()
        }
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
        if let endsAt, Date() >= endsAt { isRinging = true; lastChime = Date() }   // missed while quit: glow, don't chime
    }
}

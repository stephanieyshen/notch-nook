import AppKit
import NotchNookCore

/// Reads and writes ~/Library/Application Support/NotchNook/config.json.
enum ConfigStore {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NotchNook", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("config.json") }

    /// Loads the config, writing the defaults the first time so there's a file to edit.
    static func load() -> NookConfig {
        if let data = try? Data(contentsOf: file) {
            if let config = try? JSONDecoder().decode(NookConfig.self, from: data) { return config }
            NSLog("NotchNook: config.json could not be read; using defaults until it's fixed")
            return .default   // don't overwrite a file the user is halfway through editing
        }
        save(.default)
        return .default
    }

    static func save(_ config: NookConfig) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) { try? data.write(to: file, options: .atomic) }
    }
}

/// Everything in the drawer that isn't Spotify: moods, the daily note, the focus plant,
/// and the little spirit's cheer.
@MainActor
final class NookModel: ObservableObject {
    @Published private(set) var config: NookConfig
    @Published private(set) var activeMoodID: String?
    /// Last poke or finished focus session; makes the spirit hop.
    @Published private(set) var cheeredAt: Date?

    // Daily note
    @Published private(set) var customNote = ""
    @Published private(set) var noteDay = ""
    @Published var isEditingNote = false
    @Published var draft = ""

    // Focus plant
    @Published private(set) var focus: FocusSession?
    /// Set when a session finishes; the plant stays in bloom until tapped.
    @Published private(set) var bloomedAt: Date?
    @Published private(set) var blooms: BloomLog

    let player: SpotifyPlayer
    let weather: WeatherService
    /// Called when note editing ends so the panel can hand the keyboard back.
    var onNoteEditingEnded: (() -> Void)?

    private let defaults = UserDefaults.standard
    private var focusTimer: Timer?

    init(player: SpotifyPlayer, weather: WeatherService) {
        self.player = player
        self.weather = weather
        config = ConfigStore.load()
        blooms = (defaults.data(forKey: "blooms")).flatMap { try? JSONDecoder().decode(BloomLog.self, from: $0) } ?? BloomLog()
        focus = (defaults.data(forKey: "focus")).flatMap { try? JSONDecoder().decode(FocusSession.self, from: $0) }
        applyConfigToWeather()
        refreshDay()
        if focus != nil { startFocusTicker() }
    }

    // MARK: - Config

    func reloadConfig() {
        config = ConfigStore.load()
        if let id = activeMoodID, !config.moods.contains(where: { $0.id == id }) { activeMoodID = nil }
        applyConfigToWeather()
        weather.refresh()
    }

    func openConfig() {
        _ = ConfigStore.load()
        NSWorkspace.shared.open(ConfigStore.file)
    }

    private func applyConfigToWeather() {
        weather.fallback = (config.latitude, config.longitude)
        weather.fahrenheitOverride = config.fahrenheit
    }

    // MARK: - Moods

    var activeMood: Mood? { config.moods.first { $0.id == activeMoodID } }

    func select(_ mood: Mood) {
        if activeMoodID == mood.id {
            activeMoodID = nil   // tap again to go back to the live weather
            return
        }
        activeMoodID = mood.id
        if !mood.playlist.isEmpty { player.play(uri: mood.playlist) }
    }

    /// What to paint: live weather, unless a mood is on.
    func sceneState(now: Date) -> SceneState {
        weather.sceneState(now: now).applying(activeMood)
    }

    // MARK: - The spirit

    func cheer() { cheeredAt = Date() }

    func creatureMood(at now: Date) -> CreatureMood {
        CreatureMood.at(
            now,
            isPlaying: player.isPlaying,
            lastPlayingAt: player.lastPlayingAt,
            cheeredAt: cheeredAt,
            sleepAfter: config.sleepAfterMinutes * 60
        )
    }

    // MARK: - Daily note

    /// Picks up a new day's note (and quote) after midnight.
    func refreshDay() {
        let key = DailyNote.storageKey(for: Date())
        guard key != noteDay else { return }
        noteDay = key
        customNote = defaults.string(forKey: key) ?? ""
    }

    var noteText: String { customNote.isEmpty ? DailyNote.quote(for: Date()) : customNote }
    var noteIsCustom: Bool { !customNote.isEmpty }

    func beginEditingNote() {
        refreshDay()
        draft = customNote
        isEditingNote = true
    }

    func commitNote() {
        guard isEditingNote else { return }
        customNote = DailyNote.clean(draft)
        defaults.set(customNote, forKey: noteDay)
        isEditingNote = false
        onNoteEditingEnded?()
    }

    func cancelNote() {
        guard isEditingNote else { return }
        isEditingNote = false
        onNoteEditingEnded?()
    }

    // MARK: - Focus plant

    /// Tap on the pot: plant a seed, or clear a finished bloom.
    func tapPot() {
        if focus != nil { return }
        if bloomedAt != nil {
            bloomedAt = nil
            return
        }
        focus = FocusSession(startedAt: Date(), duration: config.focusMinutes * 60)
        saveFocus()
        startFocusTicker()
    }

    func stopFocus() {
        focus = nil
        saveFocus()
        focusTimer?.invalidate()
        focusTimer = nil
    }

    var bloomsToday: Int { blooms.count(on: Date()) }

    private func startFocusTicker() {
        focusTimer?.invalidate()
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFocus() }
        }
        checkFocus()
    }

    private func checkFocus() {
        guard let session = focus else { return }
        let now = Date()
        guard session.isComplete(at: now) else { return }
        // Count it on the day it finished (or now, if the app was closed at the time).
        blooms.record(on: min(now, session.startedAt.addingTimeInterval(session.duration)))
        if let data = try? JSONEncoder().encode(blooms) { defaults.set(data, forKey: "blooms") }
        stopFocus()
        bloomedAt = now
        cheer()
        NSSound(named: "Glass")?.play()
    }

    private func saveFocus() {
        if let focus, let data = try? JSONEncoder().encode(focus) {
            defaults.set(data, forKey: "focus")
        } else {
            defaults.removeObject(forKey: "focus")
        }
    }
}

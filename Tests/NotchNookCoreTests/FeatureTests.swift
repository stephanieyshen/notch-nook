import Foundation
import Testing
@testable import NotchNookCore

@Suite struct PlayStateHoldTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    func snap(_ state: PlayerState) -> PlaybackSnapshot {
        PlaybackSnapshot(state: state, track: nil, position: 0, sampledAt: t0)
    }

    @Test func passesThroughWithoutHold() {
        var hold = PlayStateHold()
        let out = hold.filter(snap(.playing), now: t0)
        #expect(out?.state == .playing)
    }

    /// The bug: pause, a stale "playing" poll arrives, then "paused". The stale one must be dropped.
    @Test func dropsStaleStateUntilSpotifyAgrees() {
        var hold = PlayStateHold()
        hold.expect(.paused, until: t0.addingTimeInterval(2))
        let stale = hold.filter(snap(.playing), now: t0.addingTimeInterval(0.2))
        let agreed = hold.filter(snap(.paused), now: t0.addingTimeInterval(0.4))
        let later = hold.filter(snap(.playing), now: t0.addingTimeInterval(0.6))   // e.g. resumed in Spotify
        #expect(stale == nil)
        #expect(agreed?.state == .paused)
        #expect(later?.state == .playing)
        #expect(hold.expected == nil)
    }

    @Test func givesUpAfterDeadline() {
        var hold = PlayStateHold()
        hold.expect(.paused, until: t0.addingTimeInterval(2))
        let out = hold.filter(snap(.playing), now: t0.addingTimeInterval(2.1))
        #expect(out?.state == .playing)
    }
}

@Suite struct WeatherTests {
    @Test func wmoCodes() {
        #expect(WeatherCondition(wmo: 0) == .clear)
        #expect(WeatherCondition(wmo: 2) == .partlyCloudy)
        #expect(WeatherCondition(wmo: 45) == .fog)
        #expect(WeatherCondition(wmo: 53) == .drizzle)
        #expect(WeatherCondition(wmo: 81) == .rain)
        #expect(WeatherCondition(wmo: 75) == .snow)
        #expect(WeatherCondition(wmo: 96) == .thunder)
        #expect(WeatherCondition(wmo: 12345) == .partlyCloudy)
    }

    @Test func skyPhase() {
        #expect(SkyPhase.at(hour: 12, isDay: true) == .day)
        #expect(SkyPhase.at(hour: 18, isDay: true) == .golden)
        #expect(SkyPhase.at(hour: 7, isDay: true) == .golden)
        #expect(SkyPhase.at(hour: 12, isDay: false) == .night)
        #expect(SkyPhase.guess(hour: 23) == .night)
    }

    @Test func hexColors() {
        #expect(parseHexColor("FFB46B") == 0xFFB46B)
        #expect(parseHexColor("#8fa8d6") == 0x8FA8D6)
        #expect(parseHexColor("nope") == nil)
        #expect(parseHexColor("FFF") == nil)
    }

    @Test func moodOverridesScene() {
        let live = SceneState(condition: .clear, phase: .day, cloudCover: 0.1)
        let rainy = Mood(id: "r", name: "R", symbol: "x", playlist: "", scene: .rain, tint: "8FA8D6")
        let out = live.applying(rainy)
        #expect(out.condition == .rain)
        #expect(out.tint == 0x8FA8D6)
        #expect(live.applying(nil) == live)
        let tintOnly = Mood(id: "t", name: "T", symbol: "x", playlist: "", scene: nil, tint: "FFFFFF")
        #expect(live.applying(tintOnly).condition == .clear)
    }
}

@Suite struct ConfigTests {
    @Test func partialConfigFillsDefaults() throws {
        let json = #"{"focusMinutes": 50, "moods": []}"#
        let config = try JSONDecoder().decode(NookConfig.self, from: Data(json.utf8))
        #expect(config.focusMinutes == 50)
        #expect(config.moods.isEmpty)
        #expect(config.sleepAfterMinutes == NookConfig.default.sleepAfterMinutes)
        #expect(config.latitude == NookConfig.default.latitude)
    }

    @Test func defaultRoundTrips() throws {
        let data = try JSONEncoder().encode(NookConfig.default)
        #expect(try JSONDecoder().decode(NookConfig.self, from: data) == .default)
    }

    @Test func spotifyURISanitised() {
        #expect(SpotifyURI.sanitized("spotify:playlist:37i9dQZF1DWWQRwui0ExPn") == "spotify:playlist:37i9dQZF1DWWQRwui0ExPn")
        #expect(SpotifyURI.sanitized(#"spotify:track:abc" & do shell script "x"#) == "spotify:track:abcdoshellscriptx")
        #expect(SpotifyURI.sanitized("https://example.com") == nil)
        #expect(SpotifyURI.sanitized("spotify:") == nil)
        #expect(SpotifyURI.sanitized("") == nil)
    }
}

@Suite struct CreatureTests {
    let now = Date(timeIntervalSince1970: 10_000)

    func mood(playing: Bool, last: TimeInterval?, cheered: TimeInterval? = nil) -> CreatureMood {
        CreatureMood.at(
            now, isPlaying: playing,
            lastPlayingAt: last.map { now.addingTimeInterval(-$0) },
            cheeredAt: cheered.map { now.addingTimeInterval(-$0) },
            sleepAfter: 30
        )
    }

    @Test func dancesToMusic() { #expect(mood(playing: true, last: 0) == .dancing) }
    @Test func idleRightAfterMusicStops() { #expect(mood(playing: false, last: 10) == .idle) }
    @Test func napsAfterAWhile() { #expect(mood(playing: false, last: 31) == .sleeping) }
    @Test func sleepsIfNoMusicSinceLaunch() { #expect(mood(playing: false, last: nil) == .sleeping) }
    @Test func pokeWakesItBriefly() {
        #expect(mood(playing: false, last: nil, cheered: 1) == .happy)
        #expect(mood(playing: false, last: nil, cheered: 3) == .sleeping)
    }
}

@Suite struct FocusTests {
    let t0 = Date(timeIntervalSince1970: 50_000)

    @Test func growsThroughStages() {
        let s = FocusSession(startedAt: t0, duration: 100)
        #expect(s.stage(at: t0) == .seed)
        #expect(s.stage(at: t0.addingTimeInterval(20)) == .sprout)
        #expect(s.stage(at: t0.addingTimeInterval(50)) == .leafy)
        #expect(s.stage(at: t0.addingTimeInterval(85)) == .bud)
        #expect(s.stage(at: t0.addingTimeInterval(100)) == .bloom)
    }

    @Test func remainingAndCompletion() {
        let s = FocusSession(startedAt: t0, duration: 1500)
        #expect(s.remaining(at: t0.addingTimeInterval(60)) == 1440)
        #expect(!s.isComplete(at: t0.addingTimeInterval(1499)))
        #expect(s.isComplete(at: t0.addingTimeInterval(1500)))
        #expect(s.progress(at: t0.addingTimeInterval(9999)) == 1)
        #expect(s.progress(at: t0.addingTimeInterval(-10)) == 0)
    }

    @Test func bloomLogCountsPerDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var log = BloomLog()
        log.record(on: t0, calendar: cal)
        log.record(on: t0.addingTimeInterval(60), calendar: cal)
        log.record(on: t0.addingTimeInterval(86_400), calendar: cal)
        #expect(log.count(on: t0, calendar: cal) == 2)
        #expect(log.count(on: t0.addingTimeInterval(86_400), calendar: cal) == 1)
        #expect(log.count(on: t0.addingTimeInterval(2 * 86_400), calendar: cal) == 0)
    }

    @Test func bloomLogPrunesOldDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var log = BloomLog()
        for d in 0..<70 { log.record(on: t0.addingTimeInterval(Double(d) * 86_400), calendar: cal) }
        #expect(log.counts.count == 62)
        #expect(log.count(on: t0, calendar: cal) == 0)
        #expect(log.count(on: t0.addingTimeInterval(69 * 86_400), calendar: cal) == 1)
    }
}

@Suite struct DailyNoteTests {
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    let day = Date(timeIntervalSince1970: 1_764_460_800)   // 2025-11-30 00:00 UTC

    @Test func sameQuoteAllDayDifferentTomorrow() {
        let morning = DailyNote.quote(for: day.addingTimeInterval(3_600), calendar: cal)
        let evening = DailyNote.quote(for: day.addingTimeInterval(80_000), calendar: cal)
        let tomorrow = DailyNote.quote(for: day.addingTimeInterval(90_000), calendar: cal)
        #expect(morning == evening)
        #expect(morning != tomorrow)
    }

    @Test func storageKeyIsPerDay() {
        #expect(DailyNote.storageKey(for: day, calendar: cal) == "note-2025-11-30")
    }

    @Test func cleansText() {
        #expect(DailyNote.clean("  hello\nthere  ") == "hello there")
        #expect(DailyNote.clean(String(repeating: "a", count: 200)).count == DailyNote.maxLength)
    }
}

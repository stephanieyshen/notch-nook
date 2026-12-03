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

@Suite struct PetMotionTests {
    let t0 = Date(timeIntervalSince1970: 20_000)

    @Test func ridesThePlayheadSmoothly() {
        var m = PetMotion(x: 10)
        let a = m.update(targetX: 11, now: t0)
        let b = m.update(targetX: 12.5, now: t0.addingTimeInterval(0.1))
        #expect(a.x == 11 && a.lift == 0)
        #expect(b.x == 12.5 && b.lift == 0)
        #expect(!m.isHopping)
    }

    @Test func leapsWhenThePlayheadJumps() {
        var m = PetMotion(x: 200)
        let start = m.update(targetX: 0, now: t0)                 // skipped to a new track
        let mid = m.update(targetX: 0, now: t0.addingTimeInterval(PetMotion.hopDuration / 2))
        let end = m.update(targetX: 0, now: t0.addingTimeInterval(PetMotion.hopDuration))
        #expect(start.x == 200)
        #expect(mid.x > 0 && mid.x < 200)
        #expect(mid.lift > 7)
        #expect(end.x == 0 && end.lift == 0)
        #expect(!m.isHopping)
    }

    @Test func hopsInPlace() {
        var m = PetMotion(x: 50)
        m.hop(at: t0, height: 9)
        let mid = m.update(targetX: 50, now: t0.addingTimeInterval(PetMotion.hopDuration / 2))
        #expect(mid.x == 50)
        #expect(abs(mid.lift - 9) < 1e-9)
        let after = m.update(targetX: 50, now: t0.addingTimeInterval(1))
        #expect(after.lift == 0)
    }
}

@Suite struct ListeningModeTests {
    @Test func airPodsPro2GetsEveryMode() {
        #expect(ListeningMode.available(anc: true, transparency: true, productID: 0x2014)
                == [.off, .transparency, .adaptive, .noiseCancellation])
    }

    @Test func otherModelsSkipAdaptive() {
        #expect(ListeningMode.available(anc: true, transparency: true, productID: 0x201F)
                == [.off, .transparency, .noiseCancellation])
    }

    @Test func noNoiseControlMeansNoMenu() {
        #expect(ListeningMode.available(anc: false, transparency: false, productID: 0x2014).isEmpty)
    }

    @Test func rawValuesMatchTheBluetoothStack() {
        #expect(ListeningMode(rawValue: 2) == .noiseCancellation)
        #expect(ListeningMode(rawValue: 0) == nil)
    }
}

@Suite struct WaitingMarkersTests {
    let now = Date(timeIntervalSince1970: 50_000)

    @Test func noMarkersMeansNotWaiting() { #expect(!WaitingMarkers.isWaiting(markerDates: [], now: now)) }
    @Test func freshMarkerMeansWaiting() {
        #expect(WaitingMarkers.isWaiting(markerDates: [now.addingTimeInterval(-60)], now: now))
    }
    @Test func ignoresLeftoversFromOldSessions() {
        #expect(!WaitingMarkers.isWaiting(markerDates: [now.addingTimeInterval(-WaitingMarkers.staleAfter - 1)], now: now))
    }
}

@Suite struct SoundPanelTests {
    func row(_ role: String, _ title: String) -> SoundPanel.Row { .init(role: role, title: title) }
    var rows: [SoundPanel.Row] {
        [row("AXCheckBox", "MacBook Pro Speakers"), row("AXCheckBox", "AirPods Pro, 80%"),
         row("AXHeading", "Listening Mode"), row("AXCheckBox", "Transparency"), row("AXCheckBox", "Adaptive"),
         row("AXImage", "Circle"), row("AXCheckBox", "Noise Cancellation"),
         row("AXHeading", "Conversation Awareness"), row("AXCheckBox", "Off"), row("AXCheckBox", "On")]
    }

    @Test func findsModesInTheListeningSection() {
        #expect(SoundPanel.modeIndex("Adaptive", in: rows) == 4)
        #expect(SoundPanel.modeIndex("Noise Cancellation", in: rows) == 6)
    }

    @Test func doesNotPressConversationAwarenessOff() {
        #expect(SoundPanel.modeIndex("Off", in: rows) == nil)
    }

    @Test func collapsedRowHasNoModes() {
        #expect(SoundPanel.modeIndex("Adaptive", in: Array(rows.prefix(2))) == nil)
    }
}


@Suite struct CountdownTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    // 2026-12-02 14:00:00 UTC
    let now = Date(timeIntervalSince1970: 1_796_220_000)

    func ends(_ text: String) -> TimeInterval? {
        Countdown.endDate(from: text, now: now, calendar: cal).map { $0.timeIntervalSince(now).rounded() }
    }

    @Test func plainNumberIsMinutes() { #expect(ends("25") == 1500) }
    @Test func durationsWithUnits() {
        #expect(ends("45m") == 2700)
        #expect(ends("1h") == 3600)
        #expect(ends("1h30") == 5400)
        #expect(ends("1h 30m") == 5400)
        #expect(ends("90s") == 90)
    }

    @Test func clockTimesLaterToday() {
        #expect(ends("3pm") == 3600)
        #expect(ends("3:15pm") == 4500)
        #expect(ends("15:30") == 5400)
        #expect(ends("2:30 PM") == 1800)
    }

    @Test func naturalWording() {
        #expect(ends("5 min") == 300)
        #expect(ends("10 minutes") == 600)
        #expect(ends("1 hour 30 minutes") == 5400)
        #expect(ends("2 hrs") == 7200)
        #expect(ends("in 10") == 600)
        #expect(ends("at 3pm") == 3600)
        #expect(ends("3 p.m.") == 3600)
    }

    @Test func clockWithoutAmPmPicksTheNextOne() {
        #expect(ends("3:15") == 4500)    // 3:15 pm today, not 3:15 am tomorrow
        #expect(ends("at 4") == 7200)
        #expect(ends("11:00") == 32400)  // 11 am already passed; 11 pm is next
    }

    @Test func pastClockTimeMeansTomorrow() {
        #expect(ends("9am") == 68400)
        #expect(ends("12am") == 36000)
    }

    @Test func rejectsNonsense() {
        #expect(ends("") == nil)
        #expect(ends("soon") == nil)
        #expect(ends("0") == nil)
        #expect(ends("13pm") == nil)
        #expect(ends("10:75") == nil)
    }

    @Test func formatsTheCountdown() {
        #expect(Countdown.clock(245) == "4:05")
        #expect(Countdown.clock(3723) == "1:02:03")
        #expect(Countdown.clock(0.2) == "0:01")
        #expect(Countdown.clock(-5) == "0:00")
        #expect(Countdown.short(45) == "45s")
        #expect(Countdown.short(61) == "2m")
        #expect(Countdown.short(3900) == "1h 5m")
        #expect(Countdown.short(7200) == "2h")
    }
}

@Suite struct ShelfRulesTests {
    @Test func pinsFinishedDownloads() {
        #expect(ShelfRules.shouldPin(name: "syllabus.pdf", screenshotsOnly: false))
        #expect(ShelfRules.shouldPin(name: "README", screenshotsOnly: false))
    }

    @Test func skipsDownloadsInProgressAndHiddenFiles() {
        #expect(!ShelfRules.shouldPin(name: "big.zip.crdownload", screenshotsOnly: false))
        #expect(!ShelfRules.shouldPin(name: "movie.mp4.download", screenshotsOnly: false))
        #expect(!ShelfRules.shouldPin(name: "song.mp3.part", screenshotsOnly: false))
        #expect(!ShelfRules.shouldPin(name: ".DS_Store", screenshotsOnly: false))
        #expect(!ShelfRules.shouldPin(name: ".Screenshot 2026-12-03 at 9.41.02 PM.png", screenshotsOnly: true))
    }

    @Test func onTheDesktopOnlyScreenshots() {
        #expect(ShelfRules.shouldPin(name: "Screenshot 2026-12-03 at 9.41.02 PM.png", screenshotsOnly: true))
        #expect(ShelfRules.shouldPin(name: "Screen Recording 2026-12-03 at 9.41.02 PM.mov", screenshotsOnly: true))
        #expect(!ShelfRules.shouldPin(name: "essay draft.docx", screenshotsOnly: true))
    }

    @Test func newestFirstWithoutDuplicates() {
        #expect(ShelfRules.adding(["/c", "/d"], to: ["/b", "/a"], limit: 10) == ["/d", "/c", "/b", "/a"])
        #expect(ShelfRules.adding(["/a"], to: ["/b", "/a"], limit: 10) == ["/a", "/b"])
        #expect(ShelfRules.adding(["/x"], to: ["/b", "/a"], limit: 2) == ["/x", "/b"])
    }
}

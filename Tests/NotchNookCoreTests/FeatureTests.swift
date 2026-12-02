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

@Suite struct AACPTests {
    @Test func buildsTheListeningModeCommand() {
        #expect(AACP.setListeningMode(4) == [0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0D, 0x04, 0x00, 0x00, 0x00])
    }

    @Test func readsTheModeTheAirPodsReport() {
        #expect(AACP.listeningMode(in: [0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0D, 0x03, 0x00, 0x00, 0x00]) == 3)
    }

    @Test func ignoresOtherPackets() {
        #expect(AACP.listeningMode(in: [0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0C, 0x01, 0x00]) == nil)
        #expect(AACP.listeningMode(in: AACP.handshake) == nil)
        #expect(AACP.listeningMode(in: [0x04, 0x00]) == nil)
    }

    @Test func modeValuesMatchListeningMode() {
        #expect(ListeningMode(rawValue: Int(AACP.setListeningMode(UInt8(ListeningMode.adaptive.rawValue))[7])) == .adaptive)
    }
}

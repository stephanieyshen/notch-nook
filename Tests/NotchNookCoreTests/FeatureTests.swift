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

@Suite struct BatteryTests {
    @Test func pluggingInIsNoticedOnlyOnTheChange() {
        #expect(Battery.justPluggedIn(was: false, now: true))
        #expect(!Battery.justPluggedIn(was: true, now: true))
        #expect(!Battery.justPluggedIn(was: nil, now: true))   // already plugged in at launch
        #expect(!Battery.justPluggedIn(was: true, now: false))
    }

    @Test func earbudsShowTheLowerBud() { #expect(Battery.headphoneLevel(left: 60, right: 2, single: 0, combined: 0) == 2) }
    @Test func oneBudKnown() { #expect(Battery.headphoneLevel(left: 0, right: 80, single: 0, combined: 0) == 80) }
    @Test func overEars() { #expect(Battery.headphoneLevel(left: 0, right: 0, single: 93, combined: 0) == 93) }
    @Test func unknown() { #expect(Battery.headphoneLevel(left: 0, right: 0, single: 0, combined: 0) == nil) }
    @Test func low() {
        #expect(Battery.isLow(percent: 15, charging: false))
        #expect(!Battery.isLow(percent: 15, charging: true))
        #expect(!Battery.isLow(percent: 40, charging: false))
        #expect(!Battery.isLow(percent: nil, charging: false))
    }
}

@Suite struct ClaudeSessionsTests {
    @Test func parsesAStateFile() {
        let r = ClaudeSessions.parse("asking\n/Users/me/code/notch-nook\n2920\n")
        #expect(r == ClaudeSessions.Record(state: .asking, folder: "notch-nook", pid: 2920))
    }
    @Test func parsesWithoutAPidOrFolder() {
        #expect(ClaudeSessions.parse("done\n/Users/me/x\n\n")?.pid == nil)
        #expect(ClaudeSessions.parse("working")?.folder == "somewhere")
        #expect(ClaudeSessions.parse("") == nil)
        #expect(ClaudeSessions.parse("/Users/me/code/old-marker") == nil)
    }
    @Test func onlyWorkingSessionsDontNeedYou() {
        #expect(ClaudeSessions.State.asking.needsYou)
        #expect(ClaudeSessions.State.done.needsYou)
        #expect(!ClaudeSessions.State.working.needsYou)
    }
    @Test func listsTheOnesNeedingYouFirst() {
        let t = Date(timeIntervalSince1970: 1000)
        let items: [(String, ClaudeSessions.State, Date)] = [
            ("b-working", .working, t), ("done-new", .done, t.addingTimeInterval(50)),
            ("a-working", .working, t.addingTimeInterval(9)), ("asking", .asking, t.addingTimeInterval(90)),
            ("done-old", .done, t),
        ]
        let sorted = ClaudeSessions.inOrder(items, state: { $0.1 }, since: { $0.2 }, folder: { $0.0 })
        #expect(sorted.map(\.0) == ["asking", "done-old", "done-new", "a-working", "b-working"])
    }
    @Test func picksTheWindowByItsTitle() {
        let windows: [(id: UInt32, title: String?)] = [(1, "main.swift — nook-site"), (2, "README.md — Notch-Nook"), (3, nil)]
        #expect(ClaudeSessions.window(for: "notch-nook", among: windows) == 2)
        #expect(ClaudeSessions.window(for: "nook-site", among: windows) == 1)
        #expect(ClaudeSessions.window(for: "elsewhere", among: windows) == nil)
    }
    @Test func prefersTheFolderAsTheWholeName() {
        let windows: [(id: UInt32, title: String?)] = [(1, "a.txt — notch-nook"), (2, "b.txt — nook")]
        #expect(ClaudeSessions.window(for: "nook", among: windows) == 2)
    }
    @Test func anAppWithOneWindowNeedsNoTitle() {
        #expect(ClaudeSessions.window(for: "notch-nook", among: [(id: 7, title: nil)]) == 7)
        #expect(ClaudeSessions.window(for: "notch-nook", among: [(id: 7, title: nil), (id: 8, title: nil)]) == nil)
        #expect(ClaudeSessions.window(for: "notch-nook", among: []) == nil)
    }
    @Test func agesReadShort() {
        #expect(ClaudeSessions.age(20) == "now")
        #expect(ClaudeSessions.age(260) == "4m")
        #expect(ClaudeSessions.age(7300) == "2h")
    }
}

@Suite struct ThreeFingerSwipeTests {
    /// Three fingers land at y0 and slide to each y in `path`; returns what fired.
    func run(_ path: [Double], x: [Double]? = nil, y0: Double = 0.4) -> [ThreeFingerSwipe.Direction] {
        var d = ThreeFingerSwipe()
        var out: [ThreeFingerSwipe.Direction] = []
        _ = d.feed(fingers: 1, x: 0.5, y: y0)
        _ = d.feed(fingers: 2, x: 0.5, y: y0)
        _ = d.feed(fingers: 3, x: 0.5, y: y0)
        for (i, y) in path.enumerated() {
            if let hit = d.feed(fingers: 3, x: x?[i] ?? 0.5, y: y) { out.append(hit) }
        }
        return out
    }

    @Test func upFiresOnce() { #expect(run([0.45, 0.52, 0.6, 0.7]) == [.up]) }
    @Test func downFires() { #expect(run([0.35, 0.25]) == [.down]) }
    @Test func shortMoveIgnored() { #expect(run([0.43, 0.46]) == []) }
    @Test func sidewaysIgnored() { #expect(run([0.45, 0.52], x: [0.6, 0.8]) == []) }

    @Test func fourFingersSpoil() {
        var d = ThreeFingerSwipe()
        _ = d.feed(fingers: 3, x: 0.5, y: 0.4)
        _ = d.feed(fingers: 4, x: 0.5, y: 0.4)
        let hit = d.feed(fingers: 3, x: 0.5, y: 0.7)
        #expect(hit == nil)
    }

    @Test func rearmsAfterLift() {
        var d = ThreeFingerSwipe()
        _ = d.feed(fingers: 3, x: 0.5, y: 0.4)
        let first = d.feed(fingers: 3, x: 0.5, y: 0.6)
        _ = d.feed(fingers: 0, x: 0, y: 0)
        _ = d.feed(fingers: 3, x: 0.5, y: 0.6)
        let second = d.feed(fingers: 3, x: 0.5, y: 0.4)
        #expect(first == .up)
        #expect(second == .down)
    }

    /// After sleep the trackpad's clock can start over; swipes must still count.
    @Test func clockRestartAfterSleep() {
        var d = ThreeFingerSwipe()
        _ = d.feed(fingers: 3, x: 0.5, y: 0.6, time: 50_000)
        let before = d.feed(fingers: 3, x: 0.5, y: 0.45, time: 50_000.1)
        _ = d.feed(fingers: 0, x: 0, y: 0, time: 3.0)
        _ = d.feed(fingers: 3, x: 0.5, y: 0.6, time: 3.1)
        let after = d.feed(fingers: 3, x: 0.5, y: 0.45, time: 3.2)
        #expect(before == .down)
        #expect(after == .down)
    }

    /// One swipe reported as two (lift detected mid-gesture) only counts once; a later one counts.
    @Test func doubleReportIgnored() {
        var d = ThreeFingerSwipe()
        _ = d.feed(fingers: 3, x: 0.5, y: 0.6, time: 10.0)
        let first = d.feed(fingers: 3, x: 0.5, y: 0.45, time: 10.1)
        _ = d.feed(fingers: 0, x: 0, y: 0, time: 10.3)
        _ = d.feed(fingers: 3, x: 0.5, y: 0.45, time: 10.4)
        let echo = d.feed(fingers: 3, x: 0.5, y: 0.3, time: 10.5)
        _ = d.feed(fingers: 0, x: 0, y: 0, time: 11.5)
        _ = d.feed(fingers: 3, x: 0.5, y: 0.6, time: 12.0)
        let next = d.feed(fingers: 3, x: 0.5, y: 0.45, time: 12.1)
        #expect(first == .down)
        #expect(echo == nil)
        #expect(next == .down)
    }
}

@Suite struct DesktopsTests {
    @Test func namesSkipFullScreen() {
        let spaces = [Desktops.Space(id: 1, isFullScreen: false), Desktops.Space(id: 9, isFullScreen: true),
                      Desktops.Space(id: 4, isFullScreen: false)]
        let names = Desktops.names(for: spaces) { $0 == 9 ? "Google Chrome" : nil }
        #expect(names == ["Desktop 1", "Google Chrome", "Desktop 2"])
    }

    @Test func steps() {
        #expect(Desktops.steps(from: 4, to: 1, in: [1, 9, 4, 7]) == -2)
        #expect(Desktops.steps(from: 1, to: 7, in: [1, 9, 4, 7]) == 3)
        #expect(Desktops.steps(from: 1, to: 2, in: [1, 9]) == nil)
    }

    @Test func matchByFrameThenTitle() {
        let full = [0, 0, 1512, 945]
        let screen: [(frame: [Int], title: String?)] = [(full, "Mail"), (full, "Docs"), ([10, 10, 800, 600], nil)]
        let browser: [(frame: [Int], title: String)] = [(full, "Docs"), ([10, 10, 800, 600], "News"), (full, "Mail")]
        #expect(Desktops.match(browser: browser, screen: screen) == [1, 2, 0])
    }
}

@Suite struct ClipHistoryTests {
    let t0 = Date(timeIntervalSince1970: 0)

    @Test func newestFirstNoRepeats() {
        var clips = ClipHistory.adding("a", at: t0, to: [])
        clips = ClipHistory.adding("b", at: t0, to: clips)
        clips = ClipHistory.adding("a", at: t0, to: clips)
        #expect(clips.map(\.text) == ["a", "b"])
    }

    @Test func blankIgnored() {
        let clips = ClipHistory.adding("  \n", at: t0, to: [Clip(text: "x", copiedAt: t0)])
        #expect(clips.map(\.text) == ["x"])
    }

    @Test func limitKeepsNewest() {
        var clips: [Clip] = []
        for i in 1...5 { clips = ClipHistory.adding("\(i)", at: t0, to: clips, limit: 3) }
        #expect(clips.map(\.text) == ["5", "4", "3"])
    }

    @Test func previewIsOneLine() {
        #expect(ClipHistory.preview("hello\n\n  world\tok") == "hello world ok")
        #expect(ClipHistory.preview("abcdefgh", max: 5) == "abcd…")
    }
}

@Suite struct SearchMatchTests {
    @Test func allWordsAnywhere() {
        #expect(SearchMatch.matches("gmail inbox", in: ["Inbox - Gmail", "Google Chrome"]))
        #expect(SearchMatch.matches("CAFÉ", in: ["cafe menu"]))
        #expect(!SearchMatch.matches("gmail drafts", in: ["Inbox - Gmail"]))
        #expect(SearchMatch.matches("  ", in: ["anything"]))
    }
}

@Suite struct LyricsTests {
    @Test func parsesTagsAndSorts() {
        let lrc = """
        [ar:Someone]
        [00:12.50]second
        [00:03.00][01:00.00]first and again
        [00:20:25] colon hundredths
        no tag here
        """
        let lines = Lyrics.parse(lrc: lrc)
        #expect(lines.map(\.time) == [3, 12.5, 20.25, 60])
        #expect(lines.map(\.text) == ["first and again", "second", "colon hundredths", "first and again"])
    }

    @Test func currentLine() {
        let lines = [LyricLine(time: 3, text: "a"), LyricLine(time: 10, text: "b"), LyricLine(time: 20, text: "c")]
        #expect(Lyrics.index(at: 1, in: lines) == nil)
        #expect(Lyrics.index(at: 3, in: lines) == 0)
        #expect(Lyrics.index(at: 15, in: lines) == 1)
        #expect(Lyrics.index(at: 99, in: lines) == 2)
        #expect(Lyrics.index(at: 5, in: []) == nil)
    }
}

@Suite struct PlaybackRateTests {
    @Test func snapsToQuarters() {
        #expect(PlaybackRate.snap(1.13) == 1.25)
        #expect(PlaybackRate.snap(0) == 0.25)
        #expect(PlaybackRate.snap(9) == 4)
    }

    @Test func labels() {
        #expect(PlaybackRate.label(1) == "1×")
        #expect(PlaybackRate.label(1.5) == "1.5×")
        #expect(PlaybackRate.label(0.25) == "0.25×")
    }
}

@Suite struct ShelfSelectionTests {
    @Test func toggles() {
        #expect(ShelfSelection.toggling("a", in: []) == ["a"])
        #expect(ShelfSelection.toggling("a", in: ["a", "b"]) == ["b"])
    }

    @Test func boxPicksWhatItTouches() {
        let frames = ["a": CGRect(x: 0, y: 0, width: 70, height: 80),
                      "b": CGRect(x: 80, y: 0, width: 70, height: 80),
                      "c": CGRect(x: 160, y: 0, width: 70, height: 80)]
        // Dragged right to left, from the gap after c into the middle of b.
        #expect(ShelfSelection.inBox(from: CGPoint(x: 240, y: 90), to: CGPoint(x: 120, y: 40), frames: frames) == ["b", "c"])
        #expect(ShelfSelection.inBox(from: CGPoint(x: 75, y: 85), to: CGPoint(x: 78, y: 90), frames: frames).isEmpty)
        #expect(ShelfSelection.inBox(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 5, y: 5), frames: frames).isEmpty)
    }

    @Test func dragCarriesSelectionInShelfOrder() {
        let order = ["a", "b", "c", "d"]
        #expect(ShelfSelection.dragged("c", selection: ["d", "a", "c"], order: order) == ["a", "c", "d"])
        #expect(ShelfSelection.dragged("b", selection: ["d", "a"], order: order) == ["b"])
    }
}

@Suite struct DesktopArrangementTests {
    @Test func savedOrderWinsAndNewOnesKeepTheirPlace() {
        #expect(DesktopArrangement.arrange(["a", "b", "c"], saved: ["c", "a", "b"]) == ["c", "a", "b"])
        // "n" is new, between a and b in Mission Control: it lands right after a.
        #expect(DesktopArrangement.arrange(["a", "n", "b", "c"], saved: ["c", "a", "b"]) == ["c", "a", "n", "b"])
        // A new first desktop goes first; a closed one just drops out.
        #expect(DesktopArrangement.arrange(["n", "b"], saved: ["b", "gone"]) == ["n", "b"])
        #expect(DesktopArrangement.arrange(["a", "b"], saved: []) == ["a", "b"])
    }

    @Test func movingTakesTheTargetsPlace() {
        #expect(DesktopArrangement.move("a", onto: "c", in: ["a", "b", "c"]) == ["b", "c", "a"])
        #expect(DesktopArrangement.move("c", onto: "a", in: ["a", "b", "c"]) == ["c", "a", "b"])
        #expect(DesktopArrangement.move("b", onto: "b", in: ["a", "b", "c"]) == ["a", "b", "c"])
    }

    @Test func names() {
        #expect(DesktopArrangement.customName("  work  ", usual: "Desktop 1") == "work")
        #expect(DesktopArrangement.customName("   ", usual: "Desktop 1") == nil)
        #expect(DesktopArrangement.customName("Desktop 1", usual: "Desktop 1") == nil)
    }
}

@Suite struct TidyTests {
    @Test func sameTabIgnoresFragmentsAndSlashes() {
        #expect(Tidy.key(forURL: "https://a.com/docs/#intro") == Tidy.key(forURL: "https://A.com/docs"))
        #expect(Tidy.key(forURL: "https://a.com/?q=1") != Tidy.key(forURL: "https://a.com/?q=2"))
    }
    @Test func findsRepeatsAndKeepsTheFirst() {
        let tabs = [("https://a.com/", false), ("https://b.com", false), ("https://a.com", false), ("https://a.com/#x", false)]
        #expect(Tidy.duplicates(tabs) == [2, 3])
    }
    @Test func keepsTheActiveCopy() {
        let tabs = [("https://a.com", false), ("https://a.com", true), ("", false), ("", false)]
        #expect(Tidy.duplicates(tabs) == [0])
    }
    @Test func idleOnlyMentionedWhenLong() {
        #expect(Tidy.idleLabel(600) == nil)
        #expect(Tidy.idleLabel(45 * 60) == "45m")
        #expect(Tidy.idleLabel(3 * 3600 + 100) == "3h")
        #expect(Tidy.idleLabel(3 * 86400) == "3d")
    }
}

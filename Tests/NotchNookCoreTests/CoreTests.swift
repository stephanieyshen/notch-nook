// Swift Testing, not XCTest: the Command Line Tools (no Xcode) only ship Swift Testing.
import Foundation
import Testing
@testable import NotchNookCore

@Suite struct NotchGeometryTests {
    // 14" MacBook Pro-like screen: 1512 x 982 points, 32 pt notch, ~185 pt wide.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func notchFromAuxiliaryAreas() {
        let left = CGRect(x: 0, y: 950, width: 663, height: 32)
        let right = CGRect(x: 849, y: 950, width: 663, height: 32)
        let notch = NotchGeometry.notchRect(screenFrame: screen, safeAreaTop: 32, leftArea: left, rightArea: right, menuBarHeight: 32)
        #expect(notch == CGRect(x: 663, y: 950, width: 186, height: 32))
    }

    @Test func fallbackWithoutNotch() {
        let flat = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let notch = NotchGeometry.notchRect(screenFrame: flat, safeAreaTop: 0, leftArea: nil, rightArea: nil, menuBarHeight: 25)
        #expect(notch == CGRect(x: 860, y: 1055, width: 200, height: 25))
    }

    @Test func drawerCentredUnderNotchAndFlushWithTop() {
        let notch = CGRect(x: 663, y: 950, width: 186, height: 32)
        let frame = NotchGeometry.drawerFrame(notch: notch, screenFrame: screen, size: CGSize(width: 460, height: 144))
        #expect(frame.midX == notch.midX)
        #expect(frame.maxY == screen.maxY)
        #expect(frame.width == 460)
    }

    @Test func drawerStaysOnScreen() {
        let notch = CGRect(x: 0, y: 950, width: 100, height: 32)
        let frame = NotchGeometry.drawerFrame(notch: notch, screenFrame: screen, size: CGSize(width: 460, height: 144))
        #expect(frame.minX == 0)
    }
}

@Suite struct PlaybackTests {
    let track = Track(title: "T", artist: "A", album: "B", artworkURL: nil, duration: 200)
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func positionAdvancesWhilePlaying() {
        let s = PlaybackSnapshot(state: .playing, track: track, position: 10, sampledAt: t0)
        #expect(abs(s.position(at: t0.addingTimeInterval(2.5)) - 12.5) < 1e-9)
    }

    @Test func positionFrozenWhilePaused() {
        let s = PlaybackSnapshot(state: .paused, track: track, position: 10, sampledAt: t0)
        #expect(s.position(at: t0.addingTimeInterval(30)) == 10)
    }

    @Test func positionClampedToDuration() {
        let s = PlaybackSnapshot(state: .playing, track: track, position: 199, sampledAt: t0)
        #expect(s.position(at: t0.addingTimeInterval(60)) == 200)
        #expect(s.progress(at: t0.addingTimeInterval(60)) == 1)
    }

    @Test func progressZeroWithoutTrack() {
        let s = PlaybackSnapshot(state: .stopped, track: nil, position: 0, sampledAt: t0)
        #expect(s.progress(at: t0) == 0)
    }

    @Test func formatsTime() {
        #expect(formatTime(0) == "0:00")
        #expect(formatTime(187.9) == "3:07")
        #expect(formatTime(3729) == "1:02:09")
        #expect(formatTime(-5) == "0:00")
    }
}

@Suite struct SwipeUpDetectorTests {
    typealias Step = (deltaY: CGFloat, inverted: Bool, began: Bool, momentum: Bool)

    /// Feeds the steps in order and returns what the detector said after each one.
    func run(_ steps: [Step], threshold: CGFloat = 40) -> [Bool] {
        var d = SwipeUpDetector(threshold: threshold)
        return steps.map { d.feed(deltaY: $0.deltaY, directionInverted: $0.inverted, began: $0.began, isMomentum: $0.momentum) }
    }

    @Test func naturalScrollingSwipeUpFiresOnce() {
        // Natural scrolling: fingers up => negative deltaY, inverted = true.
        let out = run([(-15, true, true, false), (-15, true, false, false), (-15, true, false, false), (-15, true, false, false)])
        #expect(out == [false, false, true, false])
    }

    @Test func classicScrollingSwipeUp() {
        #expect(run([(50, false, true, false)]) == [true])
    }

    @Test func swipeDownDoesNotFire() {
        #expect(run([(60, true, true, false)]) == [false])
    }

    @Test func momentumIgnoredAndNewGestureResets() {
        let out = run([
            (-30, true, true, false),
            (-100, true, false, true),   // momentum: ignored
            (-30, true, true, false),    // new gesture starts from zero
            (-15, true, false, false),
        ])
        #expect(out == [false, false, false, true])
    }
}

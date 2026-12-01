import SwiftUI
import NotchNookCore

/// The pet: a round, dusty-blue forest creature, with a small ink-drop friend that follows
/// it along the progress bar. Both are original characters, drawn soft like pencil and wash.
///
/// Holds their motion between frames. Not an ObservableObject: the pets are drawn in a
/// TimelineView, so it reads this every frame anyway.
@MainActor
final class Pet {
    private(set) var cheeredAt: Date?
    private var motion = PetMotion()
    private var friend = PetMotion()
    /// How far behind the creature the ink drop walks.
    static let friendGap = 17.0

    /// A control was pressed: hop, the ink drop a beat later.
    func react() {
        motion.hop(at: Date(), height: 8)
        friend.hop(at: Date().addingTimeInterval(0.12), height: 6)
    }

    /// Poked: hop higher and look happy.
    func poke() {
        cheeredAt = Date()
        motion.hop(at: Date(), height: 12)
        friend.hop(at: Date().addingTimeInterval(0.1), height: 9)
    }

    func update(targetX: Double, now: Date) -> (x: Double, lift: Double) {
        motion.update(targetX: targetX, now: now)
    }

    /// The ink drop walks behind, or in front near the start of the bar (leapfrogging over).
    func updateFriend(playheadX: Double, now: Date) -> (x: Double, lift: Double) {
        let target = playheadX >= Self.friendGap ? playheadX - Self.friendGap : playheadX + Self.friendGap
        return friend.update(targetX: target, now: now)
    }

    func mood(player: SpotifyPlayer, now: Date) -> CreatureMood {
        CreatureMood.at(now, isPlaying: player.isPlaying, lastPlayingAt: player.lastPlayingAt,
                        cheeredAt: cheeredAt, sleepAfter: 30)
    }
}

/// Muted blues from a pencil-and-watercolour palette.
enum Ink {
    static let navy = Color(red: 0.20, green: 0.29, blue: 0.47)
    static let line = Color(red: 0.17, green: 0.25, blue: 0.42)
    static let furTop = Color(red: 0.80, green: 0.85, blue: 0.92)
    static let furBottom = Color(red: 0.63, green: 0.70, blue: 0.82)
    static let cream = Color(red: 0.96, green: 0.96, blue: 0.93)
    static let paleBlue = Color(red: 0.76, green: 0.84, blue: 0.96)
    static let blush = Color(red: 0.98, green: 0.68, blue: 0.70)
}

/// Paints the creature with its feet at `center`. Soft wash fill, faint pencil line.
struct PetPainter {
    let mood: CreatureMood
    let lift: Double
    let t: Double

    func paint(_ ctx: inout GraphicsContext, center: CGPoint) {
        var bob = 0.0, squash = 0.0, breathe = 1.0
        switch mood {
        case .dancing:
            let beat = abs(sin(t * .pi * 1.6))      // about 96 bpm
            bob = beat * 1.5
            squash = (1 - beat) * 0.07
        case .idle:
            squash = sin(t * 2) * 0.02
        case .sleeping:
            squash = 0.08 + sin(t * 1.1) * 0.025
            breathe = 0.6 + 0.2 * sin(t * 1.1)
        case .happy:
            break
        }
        if lift > 0.5 { squash = -min(0.1, lift * 0.01) }   // stretch in the air

        let w = 8.5 * (1 + squash), h = 18 * (1 - squash)
        let cx = center.x, by = center.y - 1 - bob - lift

        // shadow on the bar, smaller while airborne
        let sw = max(5, 15 - lift * 0.6)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: center.y - 1.5, width: sw, height: 2.5)),
                 with: .color(.black.opacity(0.35)))

        // faint moonlit halo
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 18, y: by - h / 2 - 18, width: 36, height: 36)),
                 with: .radialGradient(Gradient(colors: [Ink.paleBlue.opacity(0.22 * breathe), .clear]),
                                       center: CGPoint(x: cx, y: by - h / 2), startRadius: 2, endRadius: 18))

        let line = GraphicsContext.Shading.color(Ink.line.opacity(0.6))
        let fur = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Ink.furTop, Ink.furBottom]),
            startPoint: CGPoint(x: cx, y: by - h), endPoint: CGPoint(x: cx, y: by))

        // ears: small rounded nubs, tipped slightly outward
        for side in [-1.0, 1.0] {
            let ear = Path(ellipseIn: CGRect(x: -2.2, y: -3.4, width: 4.4, height: 6.8))
                .applying(CGAffineTransform(rotationAngle: side * 0.32))
                .applying(CGAffineTransform(translationX: cx + side * w * 0.5, y: by - h * 0.93))
            ctx.fill(ear, with: fur)
            ctx.stroke(ear, with: line, lineWidth: 0.7)
        }

        // body: a soft pear shape
        var body = Path()
        body.move(to: CGPoint(x: cx, y: by))
        body.addCurve(to: CGPoint(x: cx - w, y: by - h * 0.42),
                      control1: CGPoint(x: cx - w * 0.95, y: by), control2: CGPoint(x: cx - w * 1.05, y: by - h * 0.2))
        body.addCurve(to: CGPoint(x: cx, y: by - h),
                      control1: CGPoint(x: cx - w * 0.95, y: by - h * 0.8), control2: CGPoint(x: cx - w * 0.55, y: by - h))
        body.addCurve(to: CGPoint(x: cx + w, y: by - h * 0.42),
                      control1: CGPoint(x: cx + w * 0.55, y: by - h), control2: CGPoint(x: cx + w * 0.95, y: by - h * 0.8))
        body.addCurve(to: CGPoint(x: cx, y: by),
                      control1: CGPoint(x: cx + w * 1.05, y: by - h * 0.2), control2: CGPoint(x: cx + w * 0.95, y: by))
        ctx.fill(body, with: fur)

        // plain cream belly, a little washed out
        ctx.fill(Path(ellipseIn: CGRect(x: cx - w * 0.58, y: by - h * 0.5, width: w * 1.16, height: h * 0.46)),
                 with: .color(Ink.cream.opacity(0.85)))

        // pencil line, drawn twice slightly apart so it feels hand-drawn
        ctx.stroke(body, with: line, lineWidth: 0.8)
        ctx.stroke(body.applying(CGAffineTransform(translationX: 0.35, y: -0.3)), with: .color(Ink.line.opacity(0.18)), lineWidth: 0.6)

        // little feet
        for side in [-1.0, 1.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: cx + side * w * 0.42 - 2, y: by - 1.6, width: 4, height: 2.4)),
                     with: .color(Ink.furBottom))
        }

        face(&ctx, cx: cx, eyeY: by - h * 0.7, w: w)

        // drifting extras: notes while dancing, z's while napping, stars when booped
        switch mood {
        case .dancing:
            let p = (t * 0.3).truncatingRemainder(dividingBy: 1)
            let note = Text("\u{266A}").font(.system(size: 7, weight: .medium)).foregroundColor(Ink.paleBlue.opacity(0.9 * (1 - p)))
            ctx.draw(note, at: CGPoint(x: cx + 10 + sin(p * 6) * 2, y: by - h - 2 - p * 12))
        case .sleeping:
            for i in 0..<2 {
                let p = (t * 0.25 + Double(i) / 2).truncatingRemainder(dividingBy: 1)
                let z = Text("z").font(.system(size: 6 + p * 3, weight: .medium, design: .rounded))
                    .foregroundColor(Ink.paleBlue.opacity(0.7 * (1 - p)))
                ctx.draw(z, at: CGPoint(x: cx + 9 + p * 6, y: by - h - p * 10))
            }
        case .happy:
            for i in 0..<3 {
                let p = (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let a = Double(i) * 2.1 + 0.5
                let at = CGPoint(x: cx + cos(a) * (11 + p * 4), y: by - h * 0.6 - sin(a) * (9 + p * 5))
                ctx.fill(Self.star(at: at, r: 2.2 * (1 - p * 0.4)), with: .color(Ink.paleBlue.opacity(1 - p)))
            }
        case .idle: break
        }
    }

    private func face(_ ctx: inout GraphicsContext, cx: Double, eyeY: Double, w: Double) {
        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        for ex in [cx - w * 0.36, cx + w * 0.36] {
            switch mood {
            case .sleeping, .happy:
                // closed: sleepy arcs down, happy arcs up
                let up = mood == .happy
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 1.1, y: eyeY))
                arc.addQuadCurve(to: CGPoint(x: ex + 1.1, y: eyeY), control: CGPoint(x: ex, y: eyeY + (up ? -1.2 : 1)))
                ctx.stroke(arc, with: .color(Ink.line.opacity(0.85)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            case .dancing, .idle:
                if blink {
                    ctx.fill(Path(CGRect(x: ex - 0.9, y: eyeY - 0.2, width: 1.8, height: 0.5)), with: .color(Ink.line))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.8, y: eyeY - 1, width: 1.6, height: 2)), with: .color(Ink.line))
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.45, y: eyeY - 0.8, width: 0.6, height: 0.6)), with: .color(.white))
                }
            }
        }
        for chx in [cx - w * 0.6, cx + w * 0.6] {
            ctx.fill(Path(ellipseIn: CGRect(x: chx - 1.3, y: eyeY + 1.3, width: 2.6, height: 1.4)),
                     with: .color(Ink.blush.opacity(0.45)))
        }
    }

    /// A soft four-point star, like the ones doodled in the margins.
    static func star(at c: CGPoint, r: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        return p
    }
}

/// The ink-drop friend: a smooth navy droplet with a swaying tip and two dot eyes.
struct FriendPainter {
    let mood: CreatureMood
    let lift: Double
    let t: Double

    func paint(_ ctx: inout GraphicsContext, center: CGPoint) {
        var bounce = 0.0, squash = 0.0
        switch mood {
        case .dancing:
            let beat = abs(sin(t * .pi * 1.6 + 0.6))   // a little off the creature's beat
            bounce = beat * 1.6
            squash = (1 - beat) * 0.1
        case .sleeping: squash = 0.15 + sin(t * 1.1) * 0.03
        case .idle: squash = sin(t * 2.3) * 0.03
        case .happy: break
        }
        if lift > 0.5 { squash = -min(0.12, lift * 0.012) }

        let r = 5.0
        let rx = r * (1 + squash), ry = r * (1 - squash)
        let cx = center.x, cy = center.y - ry - 0.8 - bounce - lift

        let sw = max(4, 9 - lift * 0.5)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: center.y - 1.3, width: sw, height: 2.2)),
                 with: .color(.black.opacity(0.3)))

        // droplet: round bottom, tip on top that sways
        let sway = sin(t * 1.7) * 1.4
        var drop = Path()
        drop.move(to: CGPoint(x: cx + sway, y: cy - ry * 2.1))
        drop.addCurve(to: CGPoint(x: cx + rx, y: cy + ry * 0.1),
                      control1: CGPoint(x: cx + rx * 0.35 + sway * 0.5, y: cy - ry * 1.4), control2: CGPoint(x: cx + rx, y: cy - ry * 0.6))
        drop.addCurve(to: CGPoint(x: cx - rx, y: cy + ry * 0.1),
                      control1: CGPoint(x: cx + rx, y: cy + ry * 1.25), control2: CGPoint(x: cx - rx, y: cy + ry * 1.25))
        drop.addCurve(to: CGPoint(x: cx + sway, y: cy - ry * 2.1),
                      control1: CGPoint(x: cx - rx, y: cy - ry * 0.6), control2: CGPoint(x: cx - rx * 0.35 + sway * 0.5, y: cy - ry * 1.4))
        ctx.fill(drop, with: .radialGradient(
            Gradient(colors: [Color(red: 0.46, green: 0.57, blue: 0.78), Color(red: 0.27, green: 0.37, blue: 0.58), Ink.navy]),
            center: CGPoint(x: cx - 1.8, y: cy - 1.8), startRadius: 0, endRadius: r * 1.6))
        // a soft glint
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx * 0.6, y: cy - ry * 0.9, width: 1.6, height: 2.2)),
                 with: .color(.white.opacity(0.35)))

        let eyeY = cy + 0.3
        for ex in [cx - 1.8, cx + 1.8] {
            if mood == .sleeping {
                ctx.fill(Path(CGRect(x: ex - 0.8, y: eyeY, width: 1.6, height: 0.45)), with: .color(.white.opacity(0.75)))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.75, y: eyeY - 0.9, width: 1.5, height: 1.8)), with: .color(.white.opacity(0.95)))
            }
        }
    }
}

/// Slow, out-of-focus motes of light drifting up through the drawer, tinted by the album.
struct DreamyBackdrop: View {
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ctx.addFilter(.blur(radius: 3))
                var seed: UInt64 = 0x5EED
                func rnd() -> Double {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return Double(seed >> 33) / Double(1 << 31)
                }
                for _ in 0..<14 {
                    let x0 = rnd() * size.width, speed = 3 + rnd() * 5, off = rnd() * size.height
                    let rad = 3 + rnd() * 9, ph = rnd() * 6.28
                    let y = size.height + 10 - (off + t * speed).truncatingRemainder(dividingBy: size.height + 20)
                    let x = x0 + sin(t * 0.2 + ph) * 12
                    let alpha = (0.05 + 0.08 * rnd()) * (0.6 + 0.4 * sin(t * 0.5 + ph))
                    ctx.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)),
                             with: .color(tint.opacity(alpha)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

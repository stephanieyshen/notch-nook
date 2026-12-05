import SwiftUI
import NotchNookCore

/// The pet: a round, dusty-blue forest creature with a sprout on its head, and a small fuzzy
/// charcoal friend that follows it along the progress bar. Drawn soft, like a watercolour wash.
///
/// Holds their motion between frames. Not an ObservableObject: the pets are drawn in a
/// TimelineView, so it reads this every frame anyway.
@MainActor
final class Pet {
    private(set) var cheeredAt: Date?
    /// The Mac's battery is low: the pets doze unless you cheer them up.
    var sleepy = false
    private var motion = PetMotion()
    private var friend = PetMotion()
    /// How far behind the creature the fuzzy friend walks.
    static let friendGap = 17.0

    /// A control was pressed: hop, the friend a beat later.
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

    private var waves = 0.0
    private var wavesAt: Date?

    /// 0...1: how lively the music waves are. Swells up while playing and settles when paused,
    /// over about a second. Safe to call several times a frame.
    func waveLevel(playing: Bool, now: Date) -> Double {
        let dt = wavesAt.map { min(0.25, max(0, now.timeIntervalSince($0))) } ?? 0
        wavesAt = now
        waves += ((playing ? 1 : 0) - waves) * min(1, dt * 2.5)
        return waves
    }

    func update(targetX: Double, now: Date) -> (x: Double, lift: Double) {
        motion.update(targetX: targetX, now: now)
    }

    /// The friend walks behind, or in front near the start of the bar (leapfrogging over).
    func updateFriend(playheadX: Double, now: Date) -> (x: Double, lift: Double) {
        let target = playheadX >= Self.friendGap ? playheadX - Self.friendGap : playheadX + Self.friendGap
        return friend.update(targetX: target, now: now)
    }

    func mood(player: SpotifyPlayer, now: Date) -> CreatureMood {
        let mood = CreatureMood.at(now, isPlaying: player.isPlaying, lastPlayingAt: player.lastPlayingAt,
                                   cheeredAt: cheeredAt, sleepAfter: 30)
        return sleepy && mood != .happy ? .sleeping : mood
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
    /// Soft lilac, for timers that are nearly up (and ringing).
    static let lilac = Color(red: 0.80, green: 0.75, blue: 0.96)
    /// Dusky periwinkle, for the timer's haze.
    static let periwinkle = Color(red: 0.62, green: 0.64, blue: 0.92)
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

        let fur = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Ink.furTop, Ink.furBottom]),
            startPoint: CGPoint(x: cx, y: by - h), endPoint: CGPoint(x: cx, y: by))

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
        // Painted as a soft wash: no outlines, edges blurred so it melts into the light.
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.6))
            // ears: pointed, tipped slightly outward, softened by the blur
            for side in [-1.0, 1.0] {
                var ear = Path()
                ear.move(to: CGPoint(x: -2.6, y: 2.5))
                ear.addQuadCurve(to: CGPoint(x: 0, y: -5.2), control: CGPoint(x: -2.2, y: -2.2))
                ear.addQuadCurve(to: CGPoint(x: 2.6, y: 2.5), control: CGPoint(x: 2.2, y: -2.2))
                ear.closeSubpath()
                ear = ear.applying(CGAffineTransform(rotationAngle: side * 0.28))
                    .applying(CGAffineTransform(translationX: cx + side * w * 0.48, y: by - h * 0.95))
                layer.fill(ear, with: fur)
            }
            layer.fill(body, with: fur)
            // moonlight catching the top edge
            layer.stroke(body, with: .color(Ink.paleBlue.opacity(0.35)), lineWidth: 0.9)
            // cream belly that fades out at its edges
            let belly = CGRect(x: cx - w * 0.62, y: by - h * 0.52, width: w * 1.24, height: h * 0.5)
            layer.fill(Path(ellipseIn: belly),
                       with: .radialGradient(Gradient(colors: [Ink.cream.opacity(0.9), Ink.cream.opacity(0.55), Ink.cream.opacity(0)]),
                                             center: CGPoint(x: belly.midX, y: belly.midY), startRadius: 0, endRadius: w * 0.68))
        }

        // little feet
        for side in [-1.0, 1.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: cx + side * w * 0.42 - 2, y: by - 1.6, width: 4, height: 2.4)),
                     with: .color(Ink.furBottom))
        }

        face(&ctx, cx: cx, eyeY: by - h * 0.7, w: w)
        sprout(&ctx, base: CGPoint(x: cx, y: by - h + 0.5))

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

    /// A little two-leaf sprout on its head, swaying in a breeze.
    private func sprout(_ ctx: inout GraphicsContext, base: CGPoint) {
        let sway = sin(t * 1.4) * 0.18
        let leafGreen = Color(red: 0.62, green: 0.80, blue: 0.62)
        var layer = ctx
        layer.addFilter(.blur(radius: 0.3))
        layer.translateBy(x: base.x, y: base.y)
        layer.rotate(by: .radians(sway))
        var stem = Path()
        stem.move(to: .zero)
        stem.addQuadCurve(to: CGPoint(x: 0.4, y: -3.6), control: CGPoint(x: -0.6, y: -1.8))
        layer.stroke(stem, with: .color(leafGreen.opacity(0.9)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
        for side in [-1.0, 1.0] {
            var leaf = Path()
            leaf.move(to: .zero)
            leaf.addQuadCurve(to: CGPoint(x: 3.4, y: 0), control: CGPoint(x: 1.6, y: -1.6))
            leaf.addQuadCurve(to: .zero, control: CGPoint(x: 1.6, y: 1.2))
            let placed = leaf.applying(CGAffineTransform(scaleX: side, y: 1).rotated(by: -0.35))
                .applying(CGAffineTransform(translationX: 0.4, y: -3.6))
            layer.fill(placed, with: .color(leafGreen.opacity(0.85)))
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

/// The friend: a soft, fuzzy little charcoal puff with bright eyes, with blue star doodles
/// drifting around it.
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
        case .sleeping: squash = 0.14 + sin(t * 1.1) * 0.03
        case .idle: squash = sin(t * 2.3) * 0.03
        case .happy: break
        }
        if lift > 0.5 { squash = -min(0.12, lift * 0.012) }

        let r = 5.0
        let rx = r * (1 + squash), ry = r * (1 - squash)
        let cx = center.x, cy = center.y - ry - 1.2 - bounce - lift

        let sw = max(4, 10 - lift * 0.5)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: center.y - 1.3, width: sw, height: 2.2)),
                 with: .color(.black.opacity(0.3)))

        // a faint cool glow so the dark puff still reads on the black drawer
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 11, y: cy - 11, width: 22, height: 22)),
                 with: .radialGradient(Gradient(colors: [Ink.paleBlue.opacity(0.22), .clear]),
                                       center: CGPoint(x: cx, y: cy), startRadius: 2, endRadius: 11))

        // fuzz: many fine wisps, gently trembling
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.4))
            for i in 0..<44 {
                let a = Double(i) / 44 * .pi * 2 + sin(Double(i) * 7.1) * 0.06
                let tremble = sin(t * 3 + Double(i) * 1.7) * 0.35
                let len = r + 1.6 + 0.9 * abs(sin(Double(i) * 3.3)) + tremble
                var wisp = Path()
                wisp.move(to: CGPoint(x: cx + cos(a) * rx * 0.6, y: cy + sin(a) * ry * 0.6))
                wisp.addLine(to: CGPoint(x: cx + cos(a) * len * (1 + squash), y: cy + sin(a) * len * (1 - squash)))
                layer.stroke(wisp, with: .color(Color(red: 0.2, green: 0.22, blue: 0.3).opacity(0.85)), lineWidth: 0.7)
            }
            layer.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)),
                       with: .radialGradient(Gradient(colors: [Color(red: 0.24, green: 0.26, blue: 0.34), Color(red: 0.08, green: 0.09, blue: 0.13)]),
                                             center: CGPoint(x: cx - 1.5, y: cy - 1.5), startRadius: 0, endRadius: r * 1.2))
        }

        // eyes: white with tiny dark pupils, closed lines while napping
        let eyeY = cy - 0.3
        for ex in [cx - 1.9, cx + 1.9] {
            if mood == .sleeping {
                ctx.fill(Path(CGRect(x: ex - 0.9, y: eyeY, width: 1.8, height: 0.45)), with: .color(.white.opacity(0.75)))
            } else {
                let blink = (t + 1.7).truncatingRemainder(dividingBy: 5.1) < 0.12
                ctx.fill(Path(ellipseIn: CGRect(x: ex - 1.1, y: eyeY - (blink ? 0.2 : 1.2), width: 2.2, height: blink ? 0.5 : 2.4)),
                         with: .color(.white.opacity(0.95)))
                if !blink {
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.4, y: eyeY - 0.5, width: 0.8, height: 0.9)), with: .color(.black))
                }
            }
        }

        // blue star doodles drifting slowly around it
        let blues = [Ink.paleBlue, Color(red: 0.55, green: 0.66, blue: 0.92), Color(red: 0.86, green: 0.91, blue: 1)]
        for i in 0..<3 {
            let p = (t * 0.18 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let a = t * 0.5 + Double(i) * 2.1
            let at = CGPoint(x: cx + cos(a) * 9, y: cy - 2 - p * 9 + sin(a) * 2)
            let fade = sin(p * .pi)
            ctx.fill(PetPainter.star(at: at, r: 1.4 + 0.5 * sin(t * 2 + Double(i))),
                     with: .color(blues[i].opacity((mood == .sleeping ? 0.4 : 0.85) * fade)))
        }
    }
}

/// Slow, out-of-focus motes of light drifting up through the drawer, tinted by the album.
/// Soft layered swells along the bottom of the drawer, tinted with the album's colour. They roll
/// while music plays and settle into a slow drift when it stops.
struct MusicWaves: View {
    let tint: Color
    let pet: Pet
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let now = timeline.date
            let level = pet.waveLevel(playing: playing, now: now)
            Canvas { ctx, size in
                let t = now.timeIntervalSinceReferenceDate
                ctx.addFilter(.blur(radius: 1.5))
                let layers: [(base: Double, amp: Double, length: Double, speed: Double, alpha: Double)] = [
                    (0.62, 6, 320, 0.22, 0.10), (0.72, 4.5, 250, -0.3, 0.09), (0.82, 3.5, 190, 0.4, 0.08),
                ]
                for (i, layer) in layers.enumerated() {
                    let breathe = 0.8 + 0.2 * sin(t * 0.35 + Double(i) * 1.7)
                    let amp = layer.amp * (0.25 + 0.75 * level) * breathe
                    let phase = t * layer.speed * 2
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for x in stride(from: 0.0, through: size.width, by: 3) {
                        let y = size.height * layer.base + sin(x / layer.length * 2 * .pi + phase) * amp
                            + sin(x / (layer.length * 1.9) - phase * 0.6) * amp * 0.3
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    ctx.fill(path, with: .linearGradient(
                        Gradient(colors: [tint.opacity(layer.alpha * (0.6 + 0.4 * level)), tint.opacity(0.01)]),
                        startPoint: CGPoint(x: 0, y: size.height * layer.base - amp),
                        endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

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

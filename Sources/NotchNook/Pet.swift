import SwiftUI
import NotchNookCore

/// The little dandelion-fluff spirit that rides the progress bar. Original character.
///
/// Holds the pet's motion between frames. Not an ObservableObject: the pet is drawn in a
/// TimelineView, so it reads this every frame anyway.
@MainActor
final class Pet {
    private(set) var cheeredAt: Date?
    private var motion = PetMotion()

    /// A control was pressed: hop.
    func react() { motion.hop(at: Date(), height: 8) }

    /// Poked: hop higher and look happy.
    func poke() {
        cheeredAt = Date()
        motion.hop(at: Date(), height: 12)
    }

    func update(targetX: Double, now: Date) -> (x: Double, lift: Double) {
        motion.update(targetX: targetX, now: now)
    }

    func mood(player: SpotifyPlayer, now: Date) -> CreatureMood {
        CreatureMood.at(now, isPlaying: player.isPlaying, lastPlayingAt: player.lastPlayingAt,
                        cheeredAt: cheeredAt, sleepAfter: 30)
    }
}

/// Paints the spirit centred on `center` (its feet at center.y). Soft light, no outlines.
struct PetPainter {
    let mood: CreatureMood
    let lift: Double
    let glow: Color
    let t: Double

    func paint(_ ctx: inout GraphicsContext, center: CGPoint) {
        var bob = 0.0, squash = 0.0, breathe = 1.0
        switch mood {
        case .dancing:
            let beat = abs(sin(t * .pi * 1.6))      // about 96 bpm
            bob = beat * 1.8
            squash = (1 - beat) * 0.08
        case .idle:
            squash = sin(t * 2) * 0.02
        case .sleeping:
            squash = 0.1 + sin(t * 1.1) * 0.03
            breathe = 0.55 + 0.15 * sin(t * 1.1)
        case .happy:
            break
        }
        // stretch in the air
        if lift > 0.5 { squash = -min(0.12, lift * 0.012) }

        let r = 7.5
        let rx = r * (1 + squash), ry = r * (1 - squash)
        let cx = center.x, cy = center.y - ry - 1 - bob - lift

        // soft shadow on the bar, smaller while airborne
        let sw = max(4, 12 - lift * 0.6)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: center.y - 1.5, width: sw, height: 2.5)),
                 with: .color(.black.opacity(0.35)))

        // halo of light, breathing with the music
        let pulse = mood == .dancing ? 0.75 + 0.25 * abs(sin(t * .pi * 1.6)) : breathe
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 16, y: cy - 16, width: 32, height: 32)),
                 with: .radialGradient(Gradient(colors: [glow.opacity(0.45 * pulse), glow.opacity(0)]),
                                       center: CGPoint(x: cx, y: cy), startRadius: 2, endRadius: 16))

        // fluff: fine filaments, softly swaying
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.35))
            for i in 0..<30 {
                let a = Double(i) / 30 * .pi * 2
                let sway = sin(t * 1.3 + Double(i)) * 0.08
                let len = r + 2.2 + 0.8 * sin(Double(i) * 2.7)
                let tip = CGPoint(x: cx + cos(a + sway) * len * (1 + squash), y: cy + sin(a + sway) * len * (1 - squash))
                var f = Path()
                f.move(to: CGPoint(x: cx + cos(a) * r * 0.5, y: cy + sin(a) * r * 0.5))
                f.addLine(to: tip)
                layer.stroke(f, with: .color(.white.opacity(0.35 * breathe + 0.1)), lineWidth: 0.6)
                layer.fill(Path(ellipseIn: CGRect(x: tip.x - 0.7, y: tip.y - 0.7, width: 1.4, height: 1.4)),
                           with: .color(.white.opacity(0.5 * breathe + 0.1)))
            }
        }

        // body: a warm, glowing puff
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)),
                 with: .radialGradient(Gradient(colors: [Color(white: 1, opacity: 0.98), Color(red: 1, green: 0.95, blue: 0.86, opacity: 0.9),
                                                         Color(red: 1, green: 0.9, blue: 0.8, opacity: 0.0)]),
                                       center: CGPoint(x: cx - 1.5, y: cy - 2), startRadius: 0, endRadius: rx * 1.15))

        face(&ctx, cx: cx, cy: cy)

        // drifting extras: rising motes while dancing, slow z's while napping
        switch mood {
        case .dancing:
            for i in 0..<3 {
                let p = (t * 0.35 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let x = cx + sin(p * 5 + Double(i) * 2) * 6
                let y = cy - 8 - p * 18
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                         with: .color(glow.opacity(0.8 * (1 - p))))
            }
        case .sleeping:
            for i in 0..<2 {
                let p = (t * 0.25 + Double(i) / 2).truncatingRemainder(dividingBy: 1)
                let text = Text("z").font(.system(size: 6 + p * 3, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.55 * (1 - p)))
                ctx.draw(text, at: CGPoint(x: cx + 8 + p * 6, y: cy - 7 - p * 10))
            }
        case .happy:
            for i in 0..<4 {
                let p = (t * 0.9 + Double(i) / 4).truncatingRemainder(dividingBy: 1)
                let a = Double(i) * 1.6 + 0.4
                let x = cx + cos(a) * (8 + p * 6), y = cy - 4 - sin(a) * (6 + p * 6)
                ctx.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)),
                         with: .color(Color(red: 1, green: 0.88, blue: 0.6).opacity(1 - p)))
            }
        case .idle: break
        }
    }

    private func face(_ ctx: inout GraphicsContext, cx: Double, cy: Double) {
        let ink = Color(red: 0.24, green: 0.18, blue: 0.16)
        let eyeY = cy - 0.2
        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        for ex in [cx - 2.4, cx + 2.4] {
            switch mood {
            case .sleeping:
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 1.1, y: eyeY))
                arc.addQuadCurve(to: CGPoint(x: ex + 1.1, y: eyeY), control: CGPoint(x: ex, y: eyeY + 1))
                ctx.stroke(arc, with: .color(ink.opacity(0.8)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            case .happy:
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 1.1, y: eyeY + 0.4))
                arc.addQuadCurve(to: CGPoint(x: ex + 1.1, y: eyeY + 0.4), control: CGPoint(x: ex, y: eyeY - 1.1))
                ctx.stroke(arc, with: .color(ink.opacity(0.85)), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))
            case .dancing, .idle:
                if blink {
                    ctx.fill(Path(CGRect(x: ex - 1, y: eyeY - 0.2, width: 2, height: 0.5)), with: .color(ink.opacity(0.8)))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.9, y: eyeY - 1.2, width: 1.8, height: 2.3)), with: .color(ink))
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 0.5, y: eyeY - 1, width: 0.7, height: 0.7)), with: .color(.white))
                }
            }
        }
        // rosy cheeks, barely there
        for chx in [cx - 4.2, cx + 4.2] {
            ctx.fill(Path(ellipseIn: CGRect(x: chx - 1.3, y: cy + 1, width: 2.6, height: 1.5)),
                     with: .color(Color(red: 1, green: 0.6, blue: 0.6).opacity(0.4)))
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

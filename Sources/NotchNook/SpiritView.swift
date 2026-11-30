import SwiftUI
import NotchNookCore

/// Pip: a little round seed-spirit with a sprout on its head, who lives under the camphor
/// tree. Original character. Bobs to the music, naps when it stops, hops when poked.
struct SpiritView: View {
    /// Read every frame, so naps begin on time without anything else redrawing.
    let mood: (Date) -> CreatureMood
    var scale: CGFloat = 1

    static let baseSize = CGSize(width: 56, height: 60)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { ctx, size in
                ctx.scaleBy(x: size.width / Self.baseSize.width, y: size.height / Self.baseSize.height)
                SpiritPainter(mood: mood(timeline.date), t: timeline.date.timeIntervalSinceReferenceDate).paint(&ctx)
            }
        }
        .frame(width: Self.baseSize.width * scale, height: Self.baseSize.height * scale)
    }
}

private struct SpiritPainter {
    let mood: CreatureMood
    let t: Double

    let ink = RGB(0x4F3A2B)
    let cream = RGB(0xF8EDD6)
    let shade = RGB(0xE6CFA8)

    func paint(_ ctx: inout GraphicsContext) {
        var bob = 0.0, squash = 0.0, sway = sin(t * 1.3) * 2, lift = 0.0
        switch mood {
        case .dancing:
            let beat = abs(sin(t * .pi * 1.6))      // about 96 bpm
            bob = beat * 5
            squash = (1 - beat) * 0.09
            sway = sin(t * .pi * 1.6) * 5
        case .idle:
            squash = sin(t * 2) * 0.02
        case .sleeping:
            squash = 0.08 + sin(t * 1.1) * 0.025
            sway = -6
            lift = 2
        case .happy:
            let hop = max(0, sin(t * 9))
            bob = hop * 4
            squash = (1 - hop) * 0.05
        }

        let cx = 28.0, ground = 54.0
        let rx = 17 * (1 + squash), ry = 15 * (1 - squash)
        let cy = ground - 4 - ry - bob + lift

        // shadow
        let sw = 30 - bob * 1.5
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: ground - 2, width: sw, height: 5)), with: .color(.black.opacity(0.18)))

        // feet
        for fx in [cx - 7, cx + 7] {
            let foot = CGRect(x: fx - 4.5, y: ground - 6 - bob * 0.4, width: 9, height: 6)
            ctx.fill(Path(ellipseIn: foot), with: .color(shade.c()))
            ctx.stroke(Path(ellipseIn: foot), with: .color(ink.c(0.8)), lineWidth: 1.1)
        }

        // sprout (drawn first so it tucks behind the head)
        let top = CGPoint(x: cx, y: cy - ry + 2)
        let tip = CGPoint(x: cx + sway, y: top.y - 11 + (mood == .sleeping ? 3 : 0))
        var stem = Path()
        stem.move(to: top)
        stem.addQuadCurve(to: tip, control: CGPoint(x: cx - sway * 0.2, y: top.y - 6))
        ctx.stroke(stem, with: .color(RGB(0x5C8F45).c()), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        leaf(&ctx, at: tip, angle: 0.4 + sway * 0.03, flip: false)
        leaf(&ctx, at: tip, angle: -0.4 + sway * 0.03, flip: true)

        // soft, slightly fuzzy body
        let body = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
        let fill = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [cream.c(), cream.c(), shade.c()]),
            center: CGPoint(x: cx - 5, y: cy - 6), startRadius: 0, endRadius: rx * 1.25
        )
        ctx.fill(Path(ellipseIn: body), with: fill)
        ctx.stroke(Path(ellipseIn: body), with: .color(ink.c(0.85)), lineWidth: 1.4)
        for i in 0..<14 {
            let a = Double(i) / 14 * .pi * 2 + 0.2
            let px = cx + cos(a) * rx, py = cy + sin(a) * ry
            var tuft = Path()
            tuft.move(to: CGPoint(x: px, y: py))
            tuft.addLine(to: CGPoint(x: px + cos(a) * 1.6, y: py + sin(a) * 1.6))
            ctx.stroke(tuft, with: .color(ink.c(0.45)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        }
        // painterly highlight
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx * 0.6, y: cy - ry * 0.75, width: rx * 0.55, height: ry * 0.35)),
                 with: .color(.white.opacity(0.55)))

        // cheeks
        for chx in [cx - 10.5, cx + 10.5] {
            ctx.fill(Path(ellipseIn: CGRect(x: chx - 3.5, y: cy + 3, width: 7, height: 4)), with: .color(RGB(0xF2A0A0).c(0.55)))
        }

        face(&ctx, cx: cx, cy: cy)

        // floating extras
        switch mood {
        case .sleeping:
            for i in 0..<3 {
                let p = (t * 0.33 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let text = Text("z").font(.system(size: 7 + p * 6, weight: .bold, design: .rounded)).foregroundColor(ink.c(0.8 * (1 - p)))
                ctx.draw(text, at: CGPoint(x: cx + 14 + p * 10, y: cy - 10 - p * 18))
            }
        case .dancing:
            for i in 0..<2 {
                let p = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                let text = Text(i == 0 ? "♪" : "♫").font(.system(size: 9 + p * 3, weight: .bold)).foregroundColor(ink.c(0.85 * (1 - p)))
                ctx.draw(text, at: CGPoint(x: cx + 18 + sin(p * 6) * 3 - Double(i) * 36, y: cy - 6 - p * 20))
            }
        case .happy:
            for i in 0..<3 {
                let p = (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let a = Double(i) * 2.1
                let x = cx + cos(a) * (14 + p * 8), y = cy - 12 - p * 10
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)),
                         with: .color(RGB(0xFFD36B).c(1 - p)))
            }
        case .idle: break
        }
    }

    private func leaf(_ ctx: inout GraphicsContext, at p: CGPoint, angle: Double, flip: Bool) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .radians(angle))
        var leaf = Path()
        leaf.move(to: .zero)
        leaf.addQuadCurve(to: CGPoint(x: flip ? 9 : -9, y: -2), control: CGPoint(x: flip ? 4 : -4, y: -6))
        leaf.addQuadCurve(to: .zero, control: CGPoint(x: flip ? 5 : -5, y: 3))
        c.fill(leaf, with: .color(RGB(flip ? 0x8DC26F : 0x6FAE55).c()))
        c.stroke(leaf, with: .color(RGB(0x3D6B2E).c(0.8)), lineWidth: 0.9)
    }

    private func face(_ ctx: inout GraphicsContext, cx: Double, cy: Double) {
        let eyeY = cy - 1
        let eyes = [cx - 6, cx + 6]
        let blinking = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        switch mood {
        case .sleeping:
            for ex in eyes {
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 3, y: eyeY))
                arc.addQuadCurve(to: CGPoint(x: ex + 3, y: eyeY), control: CGPoint(x: ex, y: eyeY + 3))
                ctx.stroke(arc, with: .color(ink.c()), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.5, y: cy + 5, width: 3, height: 3)), with: .color(ink.c(0.8)))
        case .happy:
            for ex in eyes {
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 3, y: eyeY + 1))
                arc.addQuadCurve(to: CGPoint(x: ex + 3, y: eyeY + 1), control: CGPoint(x: ex, y: eyeY - 3.5))
                ctx.stroke(arc, with: .color(ink.c()), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            mouth(&ctx, cx: cx, y: cy + 4.5, open: true)
        case .dancing, .idle:
            for ex in eyes {
                if blinking {
                    var line = Path()
                    line.move(to: CGPoint(x: ex - 2.5, y: eyeY))
                    line.addLine(to: CGPoint(x: ex + 2.5, y: eyeY))
                    ctx.stroke(line, with: .color(ink.c()), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 2.3, y: eyeY - 3, width: 4.6, height: 5.6)), with: .color(RGB(0x2A1F18).c()))
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 1.2, y: eyeY - 2.2, width: 1.6, height: 1.6)), with: .color(.white))
                }
            }
            mouth(&ctx, cx: cx, y: cy + 4.5, open: mood == .dancing)
        }
    }

    private func mouth(_ ctx: inout GraphicsContext, cx: Double, y: Double, open: Bool) {
        var m = Path()
        m.move(to: CGPoint(x: cx - 2.5, y: y))
        if open {
            m.addQuadCurve(to: CGPoint(x: cx + 2.5, y: y), control: CGPoint(x: cx, y: y + 4.5))
            m.closeSubpath()
            ctx.fill(m, with: .color(RGB(0x9C4A3E).c()))
            ctx.stroke(m, with: .color(ink.c()), lineWidth: 1)
        } else {
            m.addQuadCurve(to: CGPoint(x: cx + 2.5, y: y), control: CGPoint(x: cx, y: y + 2.5))
            ctx.stroke(m, with: .color(ink.c()), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }
}

import SwiftUI
import NotchNookCore

/// A little clay pot. Tap to plant a seed and start a focus session; the plant grows while
/// you work and blooms when time's up.
struct FocusPlantView: View {
    @ObservedObject var model: NookModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            VStack(alignment: .trailing, spacing: 3) {
                label
                if model.bloomsToday > 0 {
                    Text(String(repeating: "✿", count: min(model.bloomsToday, 6)) + (model.bloomsToday > 6 ? "+" : ""))
                        .font(.system(size: 9))
                        .foregroundStyle(RGB(0xE48FA6).c())
                        .help("\(model.bloomsToday) focus session\(model.bloomsToday == 1 ? "" : "s") today")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .modifier(PaperCard(radius: 9, opacity: 0.85))

            TimelineView(.animation(minimumInterval: 1.0 / 15)) { timeline in
                Canvas { ctx, size in
                    let progress = model.focus?.progress(at: timeline.date) ?? (model.bloomedAt != nil ? 1 : 0)
                    PlantPainter(progress: progress, planted: model.focus != nil || model.bloomedAt != nil,
                                 t: timeline.date.timeIntervalSinceReferenceDate).paint(&ctx, size: size)
                }
            }
            .frame(width: 46, height: 64)
            .contentShape(Rectangle())
            .onTapGesture { model.tapPot() }
            .help(model.focus == nil ? "Plant a seed: \(Int(model.config.focusMinutes)) minutes of focus" : "Growing…")
        }
    }

    @ViewBuilder private var label: some View {
        if let focus = model.focus {
            HStack(spacing: 5) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(formatTime(focus.remaining(at: context.date).rounded(.up)))
                        .font(Fonts.soft(12).monospacedDigit())
                }
                Button(action: model.stopFocus) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
                .help("Stop this session")
            }
            .foregroundStyle(Palette.ink.c())
        } else if model.bloomedAt != nil {
            Text("it bloomed!").font(Fonts.hand(11)).foregroundStyle(Palette.ink.c())
        } else {
            Text("tap to focus").font(Fonts.hand(11)).foregroundStyle(Palette.inkSoft.c())
        }
    }
}

private struct PlantPainter {
    let progress: Double
    let planted: Bool
    let t: Double

    func paint(_ ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        let potTop = h - 22, cx = w / 2
        let stage = PlantStage(progress: progress)

        // plant first, so the pot rim covers the stem's base
        if planted {
            let grow = min(1, progress)
            let stemH = 4 + grow * (potTop - 10)
            let sway = sin(t * 1.2) * (1 + grow * 2)
            let tip = CGPoint(x: cx + sway, y: potTop - stemH)
            var stem = Path()
            stem.move(to: CGPoint(x: cx, y: potTop + 2))
            stem.addQuadCurve(to: tip, control: CGPoint(x: cx - sway * 0.5, y: potTop - stemH * 0.5))
            ctx.stroke(stem, with: .color(Palette.moss.c()), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

            // leaf pairs appear as it grows
            let pairs = stage >= .leafy ? 3 : (stage >= .sprout ? 1 : 0)
            for i in 0..<pairs {
                let f = 0.35 + Double(i) * 0.22
                let y = potTop - stemH * f
                let x = cx + sway * f
                let len = 7 - Double(i) * 1.2
                leaf(&ctx, at: CGPoint(x: x, y: y), length: len, angle: -0.5, light: i % 2 == 0)
                leaf(&ctx, at: CGPoint(x: x, y: y), length: len, angle: .pi + 0.5, light: i % 2 == 1)
            }
            if stage == .sprout || stage == .seed {
                leaf(&ctx, at: tip, length: 5, angle: -0.9, light: true)
                leaf(&ctx, at: tip, length: 5, angle: .pi + 0.9, light: false)
            }
            if stage == .bud {
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 7, width: 7, height: 9)), with: .color(RGB(0xE48FA6).c()))
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 2, width: 7, height: 4)), with: .color(Palette.moss.c()))
            }
            if stage == .bloom {
                for k in 0..<6 {
                    let a = Double(k) / 6 * .pi * 2 + sin(t * 0.8) * 0.1
                    let px = tip.x + cos(a) * 5.5, py = tip.y + sin(a) * 5.5
                    ctx.fill(Path(ellipseIn: CGRect(x: px - 4, y: py - 4, width: 8, height: 8)), with: .color(RGB(0xF7C6D2).c()))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)), with: .color(RGB(0xF6C94C).c()))
                // a little sparkle
                let s = (sin(t * 3) + 1) / 2
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x + 9, y: tip.y - 10, width: 2.5, height: 2.5)), with: .color(RGB.white.c(s)))
            }
        }

        // clay pot
        var pot = Path()
        pot.move(to: CGPoint(x: cx - 14, y: potTop + 4))
        pot.addLine(to: CGPoint(x: cx + 14, y: potTop + 4))
        pot.addLine(to: CGPoint(x: cx + 10, y: h - 2))
        pot.addLine(to: CGPoint(x: cx - 10, y: h - 2))
        pot.closeSubpath()
        ctx.fill(pot, with: .linearGradient(Gradient(colors: [Palette.clay.mix(.white, 0.15).c(), Palette.clay.mix(.black, 0.2).c()]),
                                            startPoint: CGPoint(x: cx - 14, y: 0), endPoint: CGPoint(x: cx + 14, y: 0)))
        ctx.stroke(pot, with: .color(Palette.ink.c(0.6)), lineWidth: 1)
        let rim = CGRect(x: cx - 16, y: potTop - 1, width: 32, height: 6)
        ctx.fill(Path(roundedRect: rim, cornerRadius: 2), with: .color(Palette.clay.mix(.white, 0.1).c()))
        ctx.stroke(Path(roundedRect: rim, cornerRadius: 2), with: .color(Palette.ink.c(0.6)), lineWidth: 1)
        // soil, with a seed mound before planting
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 13, y: potTop - 1.5, width: 26, height: 4)), with: .color(RGB(0x5A4030).c()))
        if !planted {
            let wiggle = sin(t * 2) * 0.5
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 3 + wiggle, y: potTop - 4, width: 6, height: 4.5)), with: .color(RGB(0xA77B4F).c()))
        }
    }

    private func leaf(_ ctx: inout GraphicsContext, at p: CGPoint, length: Double, angle: Double, light: Bool) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .radians(angle))
        var leaf = Path()
        leaf.move(to: .zero)
        leaf.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.5, y: -length * 0.5))
        leaf.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.5, y: length * 0.35))
        c.fill(leaf, with: .color(RGB(light ? 0x8DC26F : 0x6FAE55).c()))
        c.stroke(leaf, with: .color(RGB(0x3D6B2E).c(0.7)), lineWidth: 0.7)
    }
}

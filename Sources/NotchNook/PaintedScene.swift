import SwiftUI
import NotchNookCore

/// Where things sit in the painting, shared with the drawer layout so the spirit stands
/// on the hill and the cards leave the tree uncovered.
enum SceneLayout {
    static func treeX(width w: Double) -> Double { w * 0.47 }
    static func spiritX(width w: Double) -> Double { w * 0.6 }

    /// The near hill's ridge (y, top-down) at x. A gentle rise under the big tree.
    static func groundY(x: Double, width w: Double, height h: Double) -> Double {
        let tx = treeX(width: w)
        let bump = 16 * exp(-pow((x - tx) / 120, 2))
        return h * 0.8 - bump + 3 * sin(x * 0.013 + 1.3)
    }
}

/// A softly animated, hand-painted countryside that follows the weather: summer clouds,
/// rice paddies, a farmhouse, telegraph poles and one enormous old camphor tree.
struct PaintedScene: View {
    /// Read each frame, so mood changes and weather updates show without a rebuild.
    let state: () -> SceneState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ScenePainter(state: state(), size: size, t: t).paint(&ctx)
            }
        }
    }
}

private struct SkyColors {
    var top, bottom, far, mid, near, nearLight, cloud, cloudShade, leaf, leafLight: RGB
}

private struct ScenePainter {
    let state: SceneState
    let size: CGSize
    let t: Double

    var w: Double { size.width }
    var h: Double { size.height }
    var gloom: Double { state.condition.gloom }
    var isNight: Bool { state.phase == .night }
    var isWet: Bool { [.rain, .drizzle, .thunder].contains(state.condition) }

    // MARK: Palette

    var colors: SkyColors {
        let day = SkyColors(top: RGB(0x7DB8E8), bottom: RGB(0xF4EDD0), far: RGB(0x9BB8C4), mid: RGB(0x8DB86A),
                            near: RGB(0x5C8E48), nearLight: RGB(0x93C063), cloud: RGB(0xFFFDF6), cloudShade: RGB(0xCBD6E6),
                            leaf: RGB(0x2F6B3A), leafLight: RGB(0x7DB257))
        let golden = SkyColors(top: RGB(0x6F80BF), bottom: RGB(0xF9C58E), far: RGB(0x9089A8), mid: RGB(0x7F915E),
                               near: RGB(0x506B3E), nearLight: RGB(0x8E9E58), cloud: RGB(0xFDE4CC), cloudShade: RGB(0xD2A2AE),
                               leaf: RGB(0x2E5236), leafLight: RGB(0x9A9F4E))
        let night = SkyColors(top: RGB(0x0F1936), bottom: RGB(0x36447A), far: RGB(0x283457), mid: RGB(0x20364A),
                              near: RGB(0x172A31), nearLight: RGB(0x274740), cloud: RGB(0x59638A), cloudShade: RGB(0x363E63),
                              leaf: RGB(0x102226), leafLight: RGB(0x24453E))
        let grey = SkyColors(top: RGB(0x95A3B2), bottom: RGB(0xD9D9D0), far: RGB(0x8C9B98), mid: RGB(0x6E8968),
                             near: RGB(0x4F6E4C), nearLight: RGB(0x6E8E5E), cloud: RGB(0xD5D9DE), cloudShade: RGB(0x9CA5B1),
                             leaf: RGB(0x2D4F36), leafLight: RGB(0x5D7F52))
        let greyNight = SkyColors(top: RGB(0x1B2232), bottom: RGB(0x333B52), far: RGB(0x273243), mid: RGB(0x1F2F39),
                                  near: RGB(0x17262A), nearLight: RGB(0x233937), cloud: RGB(0x4A5063), cloudShade: RGB(0x2E3446),
                                  leaf: RGB(0x0F1F22), leafLight: RGB(0x1F3733))
        let base = isNight ? night : (state.phase == .golden ? golden : day)
        let overcast = isNight ? greyNight : grey
        func m(_ a: RGB, _ b: RGB) -> RGB { a.mix(b, gloom) }
        return SkyColors(top: m(base.top, overcast.top), bottom: m(base.bottom, overcast.bottom),
                         far: m(base.far, overcast.far), mid: m(base.mid, overcast.mid),
                         near: m(base.near, overcast.near), nearLight: m(base.nearLight, overcast.nearLight),
                         cloud: m(base.cloud, overcast.cloud), cloudShade: m(base.cloudShade, overcast.cloudShade),
                         leaf: m(base.leaf, overcast.leaf), leafLight: m(base.leafLight, overcast.leafLight))
    }

    // MARK: Paint

    func paint(_ ctx: inout GraphicsContext) {
        let c = colors
        sky(&ctx, c)
        washes(&ctx, c)
        if isNight { stars(&ctx) }
        sunOrMoon(&ctx, c)
        if !isNight && gloom < 0.5 { towerCloud(&ctx, c) }
        clouds(&ctx, c, layer: 0)
        mountains(&ctx, c)
        midFields(&ctx, c)
        poles(&ctx, c)
        cottage(&ctx, c, x: w * 0.8)
        clouds(&ctx, c, layer: 1)
        if state.condition == .fog { fog(&ctx, c) }
        nearHill(&ctx, c)
        camphorTree(&ctx, c)
        if isWet { puddleRipples(&ctx, c) }
        if !isNight && !isWet && state.condition != .snow { driftingSeeds(&ctx, c) }
        precipitation(&ctx)
        if isNight && !isWet && state.condition != .snow { fireflies(&ctx) }
        if let tint = state.tint {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RGB(tint).c(0.13)))
        }
        if state.condition == .thunder { lightning(&ctx) }
        paper(&ctx)
    }

    private func sky(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [c.top.c(), c.top.mix(c.bottom, 0.55).c(), c.bottom.c()]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.62)))
    }

    /// Big soft blotches, like watercolour pooling on paper.
    private func washes(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 26))
            var r = Seeded(11)
            for i in 0..<7 {
                let x = r.range(0, w), y = r.range(-20, h * 0.55), rad = r.range(50, 120)
                let col = i % 2 == 0 ? c.bottom.mix(.white, 0.3) : c.top.mix(RGB(r: 0, g: 0, b: 0.1), 0.15)
                layer.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad * 0.6, width: rad * 2, height: rad * 1.2)),
                           with: .color(col.c(0.22)))
            }
        }
    }

    private func stars(_ ctx: inout GraphicsContext) {
        var r = Seeded(5)
        let visible = 1 - min(1, gloom * 1.4)
        guard visible > 0.05 else { return }
        for _ in 0..<50 {
            let x = r.range(0, w), y = r.range(0, h * 0.5), s = r.range(0.6, 1.8)
            let twinkle = 0.55 + 0.45 * sin(t * r.range(0.8, 2.2) + r.range(0, 6))
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)),
                     with: .color(RGB(0xFFF6D8).c(twinkle * visible)))
        }
    }

    private func sunOrMoon(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let center = CGPoint(x: w * 0.64, y: h * 0.2)
        let strength = gloom >= 0.45 ? 0.25 : 1.0
        if isNight {
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - 40, y: center.y - 40, width: 80, height: 80)),
                     with: .radialGradient(Gradient(colors: [RGB(0xFFF3C9).c(0.35 * strength), .clear]),
                                           center: center, startRadius: 6, endRadius: 40))
            ctx.drawLayer { layer in
                layer.opacity = strength
                layer.fill(Path(ellipseIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)),
                           with: .color(RGB(0xFFF4D2).c()))
                layer.blendMode = .destinationOut
                layer.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 15, width: 22, height: 22)),
                           with: .color(.black))
            }
        } else {
            let sun = state.phase == .golden ? RGB(0xFFB877) : RGB(0xFFE9A6)
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - 60, y: center.y - 60, width: 120, height: 120)),
                     with: .radialGradient(Gradient(colors: [sun.c(0.55 * strength), sun.c(0)]),
                                           center: center, startRadius: 8, endRadius: 60))
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 1.2))
                layer.fill(Path(ellipseIn: CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28)),
                           with: .color(sun.mix(.white, 0.35).c(strength)))
            }
        }
    }

    /// A towering summer cumulus sitting on the horizon, slowly breathing.
    private func towerCloud(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let baseX = w * 0.22, baseY = h * 0.5
        let breathe = sin(t * 0.15) * 2
        var r = Seeded(404)
        var puffs: [CGRect] = []
        // rows of puffs, narrowing as they rise
        for row in 0..<5 {
            let rowY = baseY - Double(row) * 17 - breathe * Double(row) * 0.3
            let span = 95 - Double(row) * 15
            let count = 5 - row / 2
            for i in 0..<count {
                let f = count == 1 ? 0.5 : Double(i) / Double(count - 1)
                let x = baseX - span / 2 + span * f + r.range(-6, 6)
                let rad = r.range(16, 24) - Double(row) * 1.5
                puffs.append(CGRect(x: x - rad, y: rowY - rad, width: rad * 2, height: rad * 2))
            }
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 2))
            layer.opacity = 0.9
            for p in puffs { layer.fill(Path(ellipseIn: p.offsetBy(dx: 3, dy: 5)), with: .color(c.cloudShade.c(0.85))) }
            for p in puffs { layer.fill(Path(ellipseIn: p), with: .color(c.cloud.c(0.95))) }
            // sunlit tops
            for p in puffs where p.minY < baseY - 30 {
                layer.fill(Path(ellipseIn: p.insetBy(dx: p.width * 0.25, dy: p.height * 0.25).offsetBy(dx: -3, dy: -4)),
                           with: .color(RGB.white.c(0.55)))
            }
        }
    }

    private func clouds(_ ctx: inout GraphicsContext, _ c: SkyColors, layer index: Int) {
        let baseCount = 2 + Int((state.cloudCover * 6).rounded())
        let count = index == 0 ? baseCount : max(1, baseCount / 2)
        var r = Seeded(UInt64(100 + index))
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: index == 0 ? 2.5 : 1.5))
            for _ in 0..<count {
                let speed = r.range(3, 9) * (index == 0 ? 0.6 : 1)
                let scale = r.range(0.6, 1.2) * (index == 0 ? 0.85 : 1)
                let span = w + 220
                let x = (r.range(0, span) + t * speed).truncatingRemainder(dividingBy: span) - 110
                let y = index == 0 ? r.range(h * 0.06, h * 0.3) : r.range(h * 0.22, h * 0.42)
                var puffs: [CGRect] = []
                let n = 5 + Int(r.range(0, 3))
                for i in 0..<n {
                    let px = x + Double(i) * 14 * scale + r.range(-4, 4)
                    let rad = r.range(10, 19) * scale * (i == 0 || i == n - 1 ? 0.75 : 1)
                    let py = y - rad * 0.55 + r.range(-3, 3)
                    puffs.append(CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2))
                }
                let baseRect = CGRect(x: x - 14 * scale, y: y - 6 * scale, width: Double(n) * 14 * scale + 16 * scale, height: 12 * scale)
                for p in puffs { layer.fill(Path(ellipseIn: p.offsetBy(dx: 0, dy: 4)), with: .color(c.cloudShade.c(0.75))) }
                layer.fill(Path(roundedRect: baseRect.offsetBy(dx: 0, dy: 3), cornerRadius: 6 * scale), with: .color(c.cloudShade.c(0.75)))
                for p in puffs { layer.fill(Path(ellipseIn: p), with: .color(c.cloud.c(0.92))) }
                layer.fill(Path(roundedRect: baseRect, cornerRadius: 6 * scale), with: .color(c.cloud.c(0.92)))
                for p in puffs.prefix(3) {
                    layer.fill(Path(ellipseIn: p.insetBy(dx: p.width * 0.28, dy: p.height * 0.28).offsetBy(dx: -2, dy: -3)),
                               with: .color(RGB.white.c(isNight ? 0.12 : 0.5)))
                }
            }
        }
    }

    private func ridge(_ f: (Double) -> Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x = 0.0
        while x <= w + 6 {
            p.addLine(to: CGPoint(x: x, y: f(x)))
            x += 6
        }
        p.addLine(to: CGPoint(x: w, y: h))
        p.closeSubpath()
        return p
    }

    /// Hazy blue mountains on the horizon.
    private func mountains(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.6))
            let back = ridge { x in self.h * 0.46 + 12 * sin(x * 0.011 + 0.4) + 7 * sin(x * 0.031) }
            layer.fill(back, with: .color(c.far.mix(c.bottom, 0.4).c()))
            let front = ridge { x in self.h * 0.53 + 10 * sin(x * 0.009 + 2.1) + 4 * sin(x * 0.04 + 1) }
            layer.fill(front, with: .color(c.far.c()))
        }
        // haze sitting in the valleys
        ctx.fill(Path(CGRect(x: 0, y: h * 0.44, width: w, height: h * 0.2)),
                 with: .linearGradient(Gradient(colors: [.clear, c.bottom.c(0.35), .clear]),
                                       startPoint: CGPoint(x: 0, y: h * 0.44), endPoint: CGPoint(x: 0, y: h * 0.64)))
    }

    private func midY(_ x: Double) -> Double { h * 0.6 + 6 * sin(x * 0.008 + 3.5) + 2 * sin(x * 0.05) }

    /// Rolling fields with rice-paddy terraces catching the light.
    private func midFields(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.8))
            layer.fill(ridge(midY), with: .linearGradient(Gradient(colors: [c.mid.mix(c.nearLight, 0.3).c(), c.mid.c()]),
                                                          startPoint: CGPoint(x: 0, y: h * 0.58), endPoint: CGPoint(x: 0, y: h)))
        }
        // paddy plots: faint, broken lines of water following the slope
        let water = isWet ? c.top.mix(.white, 0.3) : c.bottom.mix(.white, 0.25)
        for band in 0..<3 {
            var p = Path()
            let off = 7 + Double(band) * 7
            var x = 0.0
            p.move(to: CGPoint(x: 0, y: midY(0) + off))
            while x <= w {
                p.addLine(to: CGPoint(x: x, y: midY(x) + off + sin(x * 0.02 + Double(band)) * 1.5))
                x += 8
            }
            let dash = StrokeStyle(lineWidth: 0.9, dash: [46 + Double(band) * 9, 12], dashPhase: Double(band) * 23)
            ctx.stroke(p, with: .color(water.c(isNight ? 0.1 : 0.26)), style: dash)
            // alternating paddy tones between the lines
            ctx.stroke(p.offsetBy(dx: 0, dy: 3.5), with: .color(c.nearLight.c(band % 2 == 0 ? 0.22 : 0.08)), lineWidth: 5)
        }
    }

    /// Wooden telegraph poles with sagging wires, the countryside staple.
    private func poles(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let xs = [w * 0.06, w * 0.27, w * 0.7, w * 0.93]
        let wood = RGB(0x5A4634).mix(c.mid, isNight ? 0.6 : 0.25)
        var tops: [CGPoint] = []
        for x in xs {
            let base = midY(x) + 4
            let top = base - 34
            ctx.fill(Path(CGRect(x: x - 1.2, y: top, width: 2.4, height: base - top)), with: .color(wood.c()))
            ctx.fill(Path(CGRect(x: x - 6, y: top + 4, width: 12, height: 1.6)), with: .color(wood.c()))
            tops.append(CGPoint(x: x, y: top + 4.5))
        }
        for i in 0..<(tops.count - 1) {
            let a = tops[i], b = tops[i + 1]
            for dx in [-5.0, 5.0] {
                var wire = Path()
                wire.move(to: CGPoint(x: a.x + dx, y: a.y))
                wire.addQuadCurve(to: CGPoint(x: b.x + dx, y: b.y),
                                  control: CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 12))
                ctx.stroke(wire, with: .color(wood.c(0.55)), lineWidth: 0.6)
            }
        }
    }

    private func cottage(_ ctx: inout GraphicsContext, _ c: SkyColors, x: Double) {
        let base = midY(x) + 6
        let wall = RGB(0xEADBC2).mix(c.mid, isNight ? 0.55 : 0.12)
        let roof = RGB(0xB4574A).mix(c.mid, isNight ? 0.5 : 0.1)
        let wood = RGB(0x6B4B36)
        // main house with a deep eave
        ctx.fill(Path(CGRect(x: x - 14, y: base - 14, width: 28, height: 14)), with: .color(wall.c()))
        ctx.fill(Path(CGRect(x: x - 14, y: base - 3, width: 28, height: 3)), with: .color(wood.c(0.7)))
        var r = Path()
        r.move(to: CGPoint(x: x - 19, y: base - 13))
        r.addLine(to: CGPoint(x: x - 9, y: base - 25))
        r.addLine(to: CGPoint(x: x + 9, y: base - 25))
        r.addLine(to: CGPoint(x: x + 19, y: base - 13))
        r.closeSubpath()
        ctx.fill(r, with: .color(roof.c()))
        ctx.stroke(Path { p in
            p.move(to: CGPoint(x: x - 9, y: base - 25)); p.addLine(to: CGPoint(x: x + 9, y: base - 25))
        }, with: .color(roof.mix(.black, 0.3).c()), lineWidth: 1.2)
        let lit = isNight || state.phase == .golden || gloom > 0.4
        let window = CGRect(x: x - 9, y: base - 11, width: 7, height: 5)
        if lit {
            ctx.fill(Path(ellipseIn: window.insetBy(dx: -8, dy: -8)),
                     with: .radialGradient(Gradient(colors: [RGB(0xFFD27A).c(0.45), .clear]),
                                           center: CGPoint(x: window.midX, y: window.midY), startRadius: 1, endRadius: 12))
        }
        ctx.fill(Path(window), with: .color(lit ? RGB(0xFFD98A).c() : RGB(0x6E8BA0).c()))
        ctx.fill(Path(CGRect(x: x + 3, y: base - 10, width: 6, height: 10)), with: .color(wood.c()))
        // chimney smoke
        for i in 0..<4 {
            let phase = (t * 0.35 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
            let sx = x + 6 + sin(phase * 5 + Double(i)) * 3 + phase * 8
            let sy = base - 27 - phase * 22
            let rad = 2 + phase * 4
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rad, y: sy - rad, width: rad * 2, height: rad * 2)),
                     with: .color(c.cloud.c(0.35 * (1 - phase))))
        }
    }

    private func ground(_ x: Double) -> Double { SceneLayout.groundY(x: x, width: w, height: h) }

    private func nearHill(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.fill(ridge(ground), with: .linearGradient(Gradient(colors: [c.nearLight.c(), c.near.c()]),
                                                      startPoint: CGPoint(x: 0, y: h * 0.72), endPoint: CGPoint(x: 0, y: h)))
        // a worn footpath winding up to the tree
        let tx = SceneLayout.treeX(width: w)
        var path = Path()
        path.move(to: CGPoint(x: tx - 70, y: h + 2))
        path.addQuadCurve(to: CGPoint(x: tx + 4, y: ground(tx) + 3), control: CGPoint(x: tx - 10, y: h * 0.93))
        ctx.stroke(path, with: .color(RGB(0xD9C49A).mix(c.near, isNight ? 0.7 : 0.25).c(0.7)),
                   style: StrokeStyle(lineWidth: 7, lineCap: .round))
        // brushy grass tufts along the ridge, leaning in the wind
        var r = Seeded(21)
        let grass = c.near.mix(RGB(0x203A1E), 0.35)
        var x = 2.0
        while x < w {
            let y = ground(x) + 1
            let wind = sin(t * 1.4 + x * 0.04) * 1.6
            for k in 0..<3 {
                let len = r.range(4, 9)
                let lean = Double(k - 1) * 2 + wind
                var p = Path()
                p.move(to: CGPoint(x: x + Double(k), y: y))
                p.addQuadCurve(to: CGPoint(x: x + Double(k) + lean, y: y - len), control: CGPoint(x: x + Double(k), y: y - len * 0.6))
                ctx.stroke(p, with: .color(grass.c(0.7)), lineWidth: 1.1)
            }
            x += r.range(6, 11)
        }
        // tiny wildflowers
        var fr = Seeded(9)
        for _ in 0..<28 {
            let fx = fr.range(0, w)
            let fy = ground(fx) + fr.range(4, max(5, h - ground(fx) - 2))
            let col = fr.next() > 0.5 ? RGB(0xFFF4E4) : RGB(0xF3B4C2)
            ctx.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: 2.6, height: 2.6)),
                     with: .color(col.c(isNight ? 0.35 : 0.85)))
        }
    }

    /// The old camphor tree: huge, round and patient, with a straw rope and paper
    /// streamers tied around its trunk.
    private func camphorTree(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let tx = SceneLayout.treeX(width: w)
        let base = ground(tx) + 3
        let trunkTop = base - h * 0.32
        let bark = RGB(0x5E4532).mix(c.near, isNight ? 0.6 : 0.15)
        let barkLight = bark.mix(RGB(0xB59A78), isNight ? 0.05 : 0.3)

        // trunk with flared roots
        var trunk = Path()
        trunk.move(to: CGPoint(x: tx - 26, y: base + 2))
        trunk.addQuadCurve(to: CGPoint(x: tx - 10, y: base - 16), control: CGPoint(x: tx - 12, y: base - 2))
        trunk.addQuadCurve(to: CGPoint(x: tx - 8, y: trunkTop), control: CGPoint(x: tx - 7, y: base - 40))
        trunk.addLine(to: CGPoint(x: tx + 8, y: trunkTop))
        trunk.addQuadCurve(to: CGPoint(x: tx + 11, y: base - 16), control: CGPoint(x: tx + 8, y: base - 40))
        trunk.addQuadCurve(to: CGPoint(x: tx + 28, y: base + 2), control: CGPoint(x: tx + 13, y: base - 2))
        trunk.closeSubpath()
        ctx.fill(trunk, with: .linearGradient(Gradient(colors: [barkLight.c(), bark.c(), bark.mix(.black, 0.25).c()]),
                                              startPoint: CGPoint(x: tx - 14, y: 0), endPoint: CGPoint(x: tx + 14, y: 0)))
        // bark lines
        for dx in [-4.0, 1.5, 5.0] {
            var line = Path()
            line.move(to: CGPoint(x: tx + dx, y: base - 6))
            line.addQuadCurve(to: CGPoint(x: tx + dx * 0.8, y: trunkTop + 6), control: CGPoint(x: tx + dx + 2, y: (base + trunkTop) / 2))
            ctx.stroke(line, with: .color(bark.mix(.black, 0.3).c(0.5)), lineWidth: 0.8)
        }
        // big limbs reaching into the canopy
        for (dx, dy) in [(-34.0, -22.0), (30.0, -26.0), (-8.0, -34.0)] {
            var limb = Path()
            limb.move(to: CGPoint(x: tx, y: trunkTop + 8))
            limb.addQuadCurve(to: CGPoint(x: tx + dx, y: trunkTop + dy), control: CGPoint(x: tx + dx * 0.3, y: trunkTop))
            ctx.stroke(limb, with: .color(bark.c()), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }

        // canopy: a wide dome of leaf clumps. Shadowed underside, mid body, sunlit crown,
        // each clump swaying a little.
        let cy = trunkTop - h * 0.1
        let shadow = c.leaf.mix(.black, 0.2), mid = c.leaf.mix(c.leafLight, 0.45), light = c.leafLight
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.7))
            var r = Seeded(77)
            func clump(_ x: Double, _ y: Double, _ rad: Double, _ tone: RGB, _ seed: Double) {
                let sway = sin(t * 0.8 + seed * 3) * 1.4
                layer.fill(Path(ellipseIn: CGRect(x: x + sway - rad, y: y - rad * 0.85, width: rad * 2, height: rad * 1.7)),
                           with: .color(tone.c(0.97)))
            }
            for i in 0..<13 {
                let u = Double(i) / 12 * 2 - 1
                clump(tx + u * 92, cy + 14 + r.range(-4, 5) - (1 - u * u) * 4, r.range(16, 22), shadow, u)
            }
            for _ in 0..<16 {
                let u = r.range(-1, 1), v = r.range(0, 1)
                clump(tx + u * 84, cy + 4 - v * 44 * sqrt(1 - u * u), r.range(16, 23), mid, u + v)
            }
            for _ in 0..<10 {
                let u = r.range(-0.8, 0.8)
                clump(tx + u * 70 - 6, cy - 16 - (1 - u * u) * 26 + r.range(-4, 4), r.range(12, 19), light, u * 2)
            }
            // speckles of light on the leaves
            if !isNight {
                for _ in 0..<26 {
                    let x = tx + r.range(-70, 60), y = cy + r.range(-50, -4)
                    layer.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 2.4)),
                               with: .color(light.mix(RGB(0xF4F1B0), 0.5).c(0.55)))
                }
            }
        }

        // straw rope with paper streamers, tied around the trunk
        let ropeY = base - h * 0.17
        var rope = Path()
        rope.move(to: CGPoint(x: tx - 10, y: ropeY - 2))
        rope.addQuadCurve(to: CGPoint(x: tx + 10, y: ropeY - 2), control: CGPoint(x: tx, y: ropeY + 4))
        let straw = RGB(0xD9BE7A).mix(c.near, isNight ? 0.6 : 0.1)
        ctx.stroke(rope, with: .color(straw.c()), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        ctx.stroke(rope, with: .color(straw.mix(.black, 0.25).c(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
        let paperColor = RGB(0xFBF7EC).mix(c.near, isNight ? 0.6 : 0.05)
        for (i, sx) in [tx - 5.0, tx + 4.0].enumerated() {
            let flutter = sin(t * 2.2 + Double(i)) * 1.2
            var zig = Path()
            let top = ropeY + 1
            zig.move(to: CGPoint(x: sx, y: top))
            zig.addLine(to: CGPoint(x: sx + 3 + flutter, y: top + 3))
            zig.addLine(to: CGPoint(x: sx + flutter, y: top + 6))
            zig.addLine(to: CGPoint(x: sx + 3 + flutter, y: top + 9))
            zig.addLine(to: CGPoint(x: sx + flutter * 1.2, y: top + 12))
            ctx.stroke(zig, with: .color(paperColor.c()), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }

    private func puddleRipples(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        var r = Seeded(61)
        for _ in 0..<7 {
            let x = r.range(0, w), offset = r.range(0, 1)
            let y = ground(x) + r.range(10, max(12, h - ground(x) - 4))
            let phase = (t * 0.9 + offset).truncatingRemainder(dividingBy: 1)
            let rad = 1 + phase * 7
            ctx.stroke(Path(ellipseIn: CGRect(x: x - rad, y: y - rad * 0.3, width: rad * 2, height: rad * 0.6)),
                       with: .color(c.cloud.c(0.45 * (1 - phase))), lineWidth: 0.8)
        }
    }

    /// Dandelion fluff and stray leaves riding the breeze on fair days.
    private func driftingSeeds(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        var r = Seeded(88)
        for i in 0..<9 {
            let speed = r.range(10, 22), y0 = r.range(h * 0.25, h * 0.75), ph = r.range(0, 6.28)
            let span = w + 40
            let x = (r.range(0, span) + t * speed).truncatingRemainder(dividingBy: span) - 20
            let y = y0 + sin(t * 0.7 + ph) * 10
            if i % 3 == 0 {
                var leaf = Path()
                let a = sin(t * 1.5 + ph)
                leaf.addEllipse(in: CGRect(x: -3, y: -1.3, width: 6, height: 2.6))
                ctx.fill(leaf.applying(CGAffineTransform(rotationAngle: a).concatenating(CGAffineTransform(translationX: x, y: y))),
                         with: .color(c.leafLight.c(0.85)))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(RGB.white.c(0.75)))
                for k in 0..<4 {
                    let a = Double(k) * .pi / 2 + t * 0.5
                    var fil = Path()
                    fil.move(to: CGPoint(x: x, y: y))
                    fil.addLine(to: CGPoint(x: x + cos(a) * 3, y: y + sin(a) * 3))
                    ctx.stroke(fil, with: .color(RGB.white.c(0.45)), lineWidth: 0.5)
                }
            }
        }
    }

    private func precipitation(_ ctx: inout GraphicsContext) {
        switch state.condition {
        case .rain, .drizzle, .thunder:
            let count = state.condition == .drizzle ? 45 : (state.condition == .thunder ? 140 : 100)
            let len = state.condition == .drizzle ? 6.0 : 11.0
            var r = Seeded(3)
            for _ in 0..<count {
                let speed = r.range(240, 340), x0 = r.range(-20, w + 20), off = r.range(0, h + 30)
                let y = (off + t * speed).truncatingRemainder(dividingBy: h + 30) - 15
                let x = x0 - y * 0.18
                var p = Path()
                p.move(to: CGPoint(x: x, y: y))
                p.addLine(to: CGPoint(x: x - len * 0.18, y: y + len))
                ctx.stroke(p, with: .color(RGB(0xE3ECF7).c(r.range(0.25, 0.5))), lineWidth: 1)
            }
        case .snow:
            var r = Seeded(4)
            for _ in 0..<70 {
                let speed = r.range(14, 32), x0 = r.range(0, w), off = r.range(0, h + 10), s = r.range(1.4, 3)
                let y = (off + t * speed).truncatingRemainder(dividingBy: h + 10) - 5
                let x = x0 + sin(t * 0.9 + off) * 6
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)), with: .color(.white.opacity(0.85)))
            }
        default: break
        }
    }

    private func fog(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            var r = Seeded(8)
            for i in 0..<5 {
                let y = h * (0.4 + Double(i) * 0.09)
                let x = (r.range(0, w) + t * r.range(4, 10)).truncatingRemainder(dividingBy: w + 300) - 300
                layer.fill(Path(roundedRect: CGRect(x: x, y: y, width: 300, height: 16), cornerRadius: 8),
                           with: .color(c.cloud.c(0.45)))
            }
        }
    }

    private func fireflies(_ ctx: inout GraphicsContext) {
        var r = Seeded(31)
        for _ in 0..<18 {
            let bx = r.range(0, w), by = r.range(h * 0.5, h * 0.95), ph = r.range(0, 6.28)
            let x = bx + sin(t * 0.35 + ph) * 26 + sin(t * 1.1 + ph) * 4
            let y = by + cos(t * 0.45 + ph * 1.3) * 12
            let glow = pow(max(0, sin(t * 1.6 + ph * 2)), 2)
            guard glow > 0.02 else { continue }
            ctx.fill(Path(ellipseIn: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)),
                     with: .radialGradient(Gradient(colors: [RGB(0xFFE680).c(0.6 * glow), .clear]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 7))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)),
                     with: .color(RGB(0xFFF6C4).c(glow)))
        }
    }

    private func lightning(_ ctx: inout GraphicsContext) {
        let cycle = t.truncatingRemainder(dividingBy: 9)
        let flash = cycle < 0.08 || (cycle > 0.16 && cycle < 0.22) ? 0.35 : 0
        if flash > 0 { ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(flash))) }
    }

    /// Paper grain and soft edges so it reads as painted, not rendered.
    private func paper(_ ctx: inout GraphicsContext) {
        var g = ctx
        g.blendMode = .multiply
        g.opacity = 0.5
        g.draw(Image(nsImage: PaperTexture.image), in: CGRect(origin: .zero, size: size))
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [.clear, .clear, RGB(0x2B1D12).c(0.28)]),
                                       center: CGPoint(x: w / 2, y: h / 2), startRadius: 0, endRadius: w * 0.62))
    }
}

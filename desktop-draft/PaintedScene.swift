import SwiftUI
import AppKit

/// Everything the painter needs to know about what to paint.
struct SceneState: Equatable {
    var condition: WeatherCondition
    var isNight: Bool
    var isDusk: Bool
    var cloudCover: Double
    var tint: RGB?
}

/// A softly animated, hand-painted landscape that follows the weather.
struct PaintedScene: View {
    var state: SceneState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ScenePainter(state: state, size: size, t: t).paint(&ctx)
            }
        }
    }

    /// The hill the sprite stands on, as a y for a given x (shared with the drawer layout).
    static func nearHillY(x: Double, width w: Double, height h: Double) -> Double {
        let crest = 0.54 * w
        let bump = 30 * exp(-pow((x - crest) / 130, 2))
        return h * 0.82 - bump + 4 * sin(x * 0.012 + 1.3)
    }
}

private struct SkyColors {
    var top, bottom, far, mid, near, nearLight, cloud, cloudShade: RGB
}

private struct ScenePainter {
    let state: SceneState
    let size: CGSize
    let t: Double

    var w: Double { size.width }
    var h: Double { size.height }

    // MARK: Palette

    var gloom: Double {
        switch state.condition {
        case .clear: 0
        case .partlyCloudy: 0.1
        case .cloudy: 0.45
        case .fog: 0.5
        case .drizzle: 0.5
        case .rain: 0.62
        case .snow: 0.4
        case .thunder: 0.8
        }
    }

    var colors: SkyColors {
        let day = SkyColors(top: RGB(0x86BEE6), bottom: RGB(0xF5EBCB), far: RGB(0x9DBBB0), mid: RGB(0x86AE6E),
                            near: RGB(0x5F8D4B), nearLight: RGB(0x8DB862), cloud: RGB(0xFFFDF7), cloudShade: RGB(0xD5DDE8))
        let dusk = SkyColors(top: RGB(0x7381BE), bottom: RGB(0xF7C08C), far: RGB(0x8D8CA8), mid: RGB(0x6F8461),
                             near: RGB(0x4D6A40), nearLight: RGB(0x7C9658), cloud: RGB(0xFCE3CF), cloudShade: RGB(0xC9A7B4))
        let night = SkyColors(top: RGB(0x101A38), bottom: RGB(0x39457A), far: RGB(0x2A3658), mid: RGB(0x22384A),
                              near: RGB(0x1A2D33), nearLight: RGB(0x2B4A45), cloud: RGB(0x5B6488), cloudShade: RGB(0x3A4166))
        let grey = SkyColors(top: RGB(0x98A4B1), bottom: RGB(0xD8D8D0), far: RGB(0x8E9C96), mid: RGB(0x6D8668),
                             near: RGB(0x52704E), nearLight: RGB(0x6F8E5F), cloud: RGB(0xD3D7DC), cloudShade: RGB(0x9EA6B1))
        let greyNight = SkyColors(top: RGB(0x1C2232), bottom: RGB(0x343B52), far: RGB(0x283244), mid: RGB(0x20303A),
                                  near: RGB(0x18272B), nearLight: RGB(0x253A38), cloud: RGB(0x4A5063), cloudShade: RGB(0x2F3446))
        let base = state.isNight ? night : (state.isDusk ? dusk : day)
        let overcast = state.isNight ? greyNight : grey
        func m(_ a: RGB, _ b: RGB) -> RGB { a.mix(b, gloom) }
        return SkyColors(top: m(base.top, overcast.top), bottom: m(base.bottom, overcast.bottom),
                         far: m(base.far, overcast.far), mid: m(base.mid, overcast.mid),
                         near: m(base.near, overcast.near), nearLight: m(base.nearLight, overcast.nearLight),
                         cloud: m(base.cloud, overcast.cloud), cloudShade: m(base.cloudShade, overcast.cloudShade))
    }

    // MARK: Paint

    func paint(_ ctx: inout GraphicsContext) {
        let c = colors
        sky(&ctx, c)
        washes(&ctx, c)
        if state.isNight { stars(&ctx) }
        sunOrMoon(&ctx, c)
        clouds(&ctx, c, layer: 0)
        farHills(&ctx, c)
        midHill(&ctx, c)
        clouds(&ctx, c, layer: 1)
        if state.condition == .fog { fog(&ctx, c) }
        nearHill(&ctx, c)
        precipitation(&ctx)
        if state.isNight && ![.rain, .thunder, .snow].contains(state.condition) { fireflies(&ctx) }
        if let tint = state.tint {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tint.c(0.13)))
        }
        if state.condition == .thunder { lightning(&ctx) }
        paper(&ctx)
    }

    private func sky(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [c.top.c(), c.top.mix(c.bottom, 0.55).c(), c.bottom.c()]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.8)))
    }

    /// Big soft blotches, like watercolor pooling on paper.
    private func washes(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 28))
            var r = Seeded(11)
            for i in 0..<7 {
                let x = r.range(0, w), y = r.range(-20, h * 0.6), rad = r.range(50, 120)
                let col = i % 2 == 0 ? c.bottom.mix(.init(r: 1, g: 1, b: 1), 0.3) : c.top.mix(.init(r: 0, g: 0, b: 0.1), 0.15)
                layer.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad * 0.6, width: rad * 2, height: rad * 1.2)),
                           with: .color(col.c(0.22)))
            }
        }
    }

    private func stars(_ ctx: inout GraphicsContext) {
        var r = Seeded(5)
        let visible = 1 - min(1, gloom * 1.4)
        guard visible > 0.05 else { return }
        for _ in 0..<46 {
            let x = r.range(0, w), y = r.range(0, h * 0.55), s = r.range(0.6, 1.7)
            let tw = 0.55 + 0.45 * sin(t * r.range(0.8, 2.2) + r.range(0, 6))
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)),
                     with: .color(RGB(0xFFF6D8).c(tw * visible)))
        }
    }

    private func sunOrMoon(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let center = CGPoint(x: w * 0.6, y: h * 0.2)
        let hidden = state.condition == .cloudy || gloom >= 0.5
        let strength = hidden ? 0.25 : 1.0
        if state.isNight {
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
            let sun = state.isDusk ? RGB(0xFFB877) : RGB(0xFFE9A6)
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - 55, y: center.y - 55, width: 110, height: 110)),
                     with: .radialGradient(Gradient(colors: [sun.c(0.55 * strength), sun.c(0.0)]),
                                           center: center, startRadius: 8, endRadius: 55))
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 1.2))
                layer.fill(Path(ellipseIn: CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28)),
                           with: .color(sun.mix(.init(r: 1, g: 1, b: 1), 0.35).c(strength)))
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
                let scale = r.range(0.6, 1.25) * (index == 0 ? 0.85 : 1)
                let span = w + 220
                let x = (r.range(0, span) + t * speed).truncatingRemainder(dividingBy: span) - 110
                let y = index == 0 ? r.range(h * 0.08, h * 0.35) : r.range(h * 0.25, h * 0.5)
                var puffs: [CGRect] = []
                let n = 5 + Int(r.range(0, 3))
                for i in 0..<n {
                    let px = x + Double(i) * 14 * scale + r.range(-4, 4)
                    let rad = r.range(10, 19) * scale * (i == 0 || i == n - 1 ? 0.75 : 1)
                    let py = y - rad * 0.55 + r.range(-3, 3)
                    puffs.append(CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2))
                }
                let baseRect = CGRect(x: x - 14 * scale, y: y - 6 * scale, width: Double(n) * 14 * scale + 16 * scale, height: 12 * scale)
                // shadow underside, body, then a sunlit highlight
                for p in puffs { layer.fill(Path(ellipseIn: p.offsetBy(dx: 0, dy: 4)), with: .color(c.cloudShade.c(0.75))) }
                layer.fill(Path(roundedRect: baseRect.offsetBy(dx: 0, dy: 3), cornerRadius: 6 * scale), with: .color(c.cloudShade.c(0.75)))
                for p in puffs { layer.fill(Path(ellipseIn: p), with: .color(c.cloud.c(0.92))) }
                layer.fill(Path(roundedRect: baseRect, cornerRadius: 6 * scale), with: .color(c.cloud.c(0.92)))
                for p in puffs.prefix(3) {
                    layer.fill(Path(ellipseIn: p.insetBy(dx: p.width * 0.28, dy: p.height * 0.28).offsetBy(dx: -2, dy: -3)),
                               with: .color(RGB(0xFFFFFF).c(state.isNight ? 0.12 : 0.5)))
                }
            }
        }
    }

    private func hill(_ f: (Double) -> Double) -> Path {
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

    private func farHills(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.6))
            let back = hill { x in h * 0.5 + 10 * sin(x * 0.011 + 0.4) + 6 * sin(x * 0.031) }
            layer.fill(back, with: .color(c.far.mix(c.bottom, 0.35).c()))
            let front = hill { x in h * 0.57 + 12 * sin(x * 0.009 + 2.1) + 4 * sin(x * 0.04 + 1) }
            layer.fill(front, with: .color(c.far.c()))
        }
        // haze sitting in the valleys
        ctx.fill(Path(CGRect(x: 0, y: h * 0.46, width: w, height: h * 0.2)),
                 with: .linearGradient(Gradient(colors: [.clear, c.bottom.c(0.35), .clear]),
                                       startPoint: CGPoint(x: 0, y: h * 0.46), endPoint: CGPoint(x: 0, y: h * 0.66)))
    }

    private func midY(_ x: Double) -> Double { h * 0.66 + 9 * sin(x * 0.008 + 3.5) + 3 * sin(x * 0.05) }

    private func midHill(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.8))
            layer.fill(hill(midY), with: .linearGradient(Gradient(colors: [c.mid.mix(c.nearLight, 0.3).c(), c.mid.c()]),
                                                         startPoint: CGPoint(x: 0, y: h * 0.6), endPoint: CGPoint(x: 0, y: h)))
        }
        tree(&ctx, c, x: w * 0.4)
        cottage(&ctx, c, x: w * 0.71)
    }

    private func tree(_ ctx: inout GraphicsContext, _ c: SkyColors, x: Double) {
        let base = midY(x) + 2
        let sway = sin(t * 0.9) * 1.2
        var trunk = Path()
        trunk.move(to: CGPoint(x: x - 3, y: base))
        trunk.addQuadCurve(to: CGPoint(x: x - 1 + sway * 0.3, y: base - 26), control: CGPoint(x: x - 1, y: base - 12))
        trunk.addLine(to: CGPoint(x: x + 2 + sway * 0.3, y: base - 26))
        trunk.addQuadCurve(to: CGPoint(x: x + 4, y: base), control: CGPoint(x: x + 2, y: base - 12))
        trunk.closeSubpath()
        ctx.fill(trunk, with: .color(RGB(0x6B4B36).mix(c.near, state.isNight ? 0.6 : 0.15).c()))
        let dark = c.near.mix(RGB(0x1E3A22), 0.25), light = c.nearLight.mix(RGB(0xC9E08A), state.isNight ? 0 : 0.25)
        var r = Seeded(77)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.6))
            for i in 0..<9 {
                let dx = r.range(-16, 16) + sway, dy = r.range(-50, -26), rad = r.range(8, 13)
                let col = i < 5 ? dark : light
                layer.fill(Path(ellipseIn: CGRect(x: x + dx - rad, y: base + dy - rad, width: rad * 2, height: rad * 1.8)),
                           with: .color(col.c(0.95)))
            }
        }
    }

    private func cottage(_ ctx: inout GraphicsContext, _ c: SkyColors, x: Double) {
        let base = midY(x) + 3
        let wall = RGB(0xEADBC2).mix(c.mid, state.isNight ? 0.55 : 0.12)
        let roof = RGB(0xB45F4A).mix(c.mid, state.isNight ? 0.5 : 0.1)
        ctx.fill(Path(CGRect(x: x - 11, y: base - 13, width: 22, height: 13)), with: .color(wall.c()))
        var r = Path()
        r.move(to: CGPoint(x: x - 14, y: base - 12))
        r.addLine(to: CGPoint(x: x - 1, y: base - 25))
        r.addLine(to: CGPoint(x: x + 14, y: base - 12))
        r.closeSubpath()
        ctx.fill(r, with: .color(roof.c()))
        ctx.fill(Path(CGRect(x: x + 5, y: base - 26, width: 3.5, height: 8)), with: .color(roof.mix(.init(r: 0, g: 0, b: 0), 0.2).c()))
        let lit = state.isNight || state.isDusk || gloom > 0.4
        let window = CGRect(x: x - 7, y: base - 9, width: 5, height: 5)
        if lit {
            ctx.fill(Path(ellipseIn: window.insetBy(dx: -8, dy: -8)),
                     with: .radialGradient(Gradient(colors: [RGB(0xFFD27A).c(0.45), .clear]),
                                           center: CGPoint(x: window.midX, y: window.midY), startRadius: 1, endRadius: 12))
        }
        ctx.fill(Path(window), with: .color(lit ? RGB(0xFFD98A).c() : RGB(0x6E8BA0).c()))
        ctx.fill(Path(CGRect(x: x + 3, y: base - 8, width: 4, height: 8)), with: .color(RGB(0x6B4B36).c()))
        // chimney smoke
        for i in 0..<4 {
            let phase = (t * 0.35 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
            let sx = x + 7 + sin(phase * 5 + Double(i)) * 3 + phase * 8
            let sy = base - 28 - phase * 22
            let rad = 2 + phase * 4
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rad, y: sy - rad, width: rad * 2, height: rad * 2)),
                     with: .color(c.cloud.c(0.35 * (1 - phase))))
        }
    }

    private func nearHill(_ ctx: inout GraphicsContext, _ c: SkyColors) {
        let f: (Double) -> Double = { x in PaintedScene.nearHillY(x: x, width: w, height: h) }
        ctx.fill(hill(f), with: .linearGradient(Gradient(colors: [c.nearLight.c(), c.near.c()]),
                                                startPoint: CGPoint(x: 0, y: h * 0.7), endPoint: CGPoint(x: 0, y: h)))
        // brushy grass tufts along the ridge
        var r = Seeded(21)
        let grass = c.near.mix(RGB(0x203A1E), 0.35)
        var x = 2.0
        while x < w {
            let y = f(x) + 1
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
        for _ in 0..<26 {
            let fx = fr.range(0, w)
            let fy = f(fx) + fr.range(4, h - f(fx) - 2)
            let col = fr.next() > 0.5 ? RGB(0xFFF4E4) : RGB(0xF3B4C2)
            ctx.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: 2.6, height: 2.6)),
                     with: .color(col.c(state.isNight ? 0.35 : 0.85)))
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
                let y = h * (0.42 + Double(i) * 0.09)
                let x = (r.range(0, w) + t * r.range(4, 10)).truncatingRemainder(dividingBy: w + 300) - 300
                layer.fill(Path(roundedRect: CGRect(x: x, y: y, width: 300, height: 16), cornerRadius: 8),
                           with: .color(c.cloud.c(0.45)))
            }
        }
    }

    private func fireflies(_ ctx: inout GraphicsContext) {
        var r = Seeded(31)
        for _ in 0..<16 {
            let bx = r.range(0, w), by = r.range(h * 0.55, h * 0.95), ph = r.range(0, 6.28)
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

    /// Paper grain + soft edges so it reads as painted, not rendered.
    private func paper(_ ctx: inout GraphicsContext) {
        var g = ctx
        g.blendMode = .multiply
        g.opacity = 0.55
        g.draw(Image(nsImage: PaperTexture.image), in: CGRect(origin: .zero, size: size))
        let center = CGPoint(x: w / 2, y: h / 2)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [.clear, .clear, RGB(0x2B1D12).c(0.28)]),
                                       center: center, startRadius: 0, endRadius: w * 0.62))
    }
}

/// A one-time generated watercolor-paper grain.
enum PaperTexture {
    static let image: NSImage = {
        let width = 640, height = 220
        var r = Seeded(2024)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // fine grain plus faint fibrous streaks
                let fiber = sin(Double(x) * 0.09 + Double(y) * 0.41) * sin(Double(y) * 0.07) * 8
                let v = 236 + r.range(-14, 14) + fiber
                let i = (y * width + x) * 4
                let b = UInt8(max(0, min(255, v)))
                pixels[i] = b; pixels[i + 1] = UInt8(max(0, min(255, v - 3))); pixels[i + 2] = UInt8(max(0, min(255, v - 9))); pixels[i + 3] = 255
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
    }()
}

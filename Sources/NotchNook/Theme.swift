import SwiftUI
import AppKit

/// A plain RGB colour we can mix freely (SwiftUI's Color can't be lerped easily).
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    static let white = RGB(r: 1, g: 1, b: 1)
    static let black = RGB(r: 0, g: 0, b: 0)

    func mix(_ other: RGB, _ t: Double) -> RGB {
        let t = max(0, min(1, t))
        return RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func c(_ alpha: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: alpha) }
}

/// Deterministic pseudo-random numbers so painted details stay put between frames.
struct Seeded {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

/// Paper-and-ink colours for the cards that sit on the painting.
enum Palette {
    static let paper = RGB(0xFBF4E2)
    static let ink = RGB(0x4A3628)
    static let inkSoft = RGB(0x7A6250)
    static let moss = RGB(0x5C8F45)
    static let clay = RGB(0xC0714F)
}

enum Fonts {
    /// Handwritten, for notes and labels. Both ship with macOS.
    static func hand(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", size: size) }
    static func soft(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Paper card look: cream, faint ink border, soft shadow.
struct PaperCard: ViewModifier {
    var radius: CGFloat = 12
    var opacity: Double = 0.92

    func body(content: Content) -> some View {
        content
            .background(Palette.paper.c(opacity), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Palette.ink.c(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
    }
}

/// A one-time generated watercolour-paper grain, multiplied over the painting.
enum PaperTexture {
    static let image: NSImage = {
        let width = 680, height = 240
        var r = Seeded(2024)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // fine grain plus faint fibrous streaks
                let fiber = sin(Double(x) * 0.09 + Double(y) * 0.41) * sin(Double(y) * 0.07) * 8
                let v = 236 + r.range(-14, 14) + fiber
                let i = (y * width + x) * 4
                pixels[i] = UInt8(max(0, min(255, v)))
                pixels[i + 1] = UInt8(max(0, min(255, v - 3)))
                pixels[i + 2] = UInt8(max(0, min(255, v - 9)))
                pixels[i + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return NSImage(size: NSSize(width: 1, height: 1)) }
        return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
    }()
}

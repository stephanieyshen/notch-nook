import SwiftUI
import AppKit

/// A plain RGB color we can mix freely (SwiftUI's Color can't be lerped easily).
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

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

enum Palette {
    static let paper = RGB(0xFBF4E2)
    static let ink = RGB(0x4A3628)
    static let inkSoft = RGB(0x7A6250)
}

enum Fonts {
    static func hand(_ size: CGFloat) -> Font { .custom("BradleyHandITCTT-Bold", size: size) }
    static func note(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", size: size) }
}

@MainActor
enum AppleScript {
    private static var cache: [String: NSAppleScript] = [:]

    /// Runs AppleScript source, caching compiled scripts. Returns nil on error.
    @discardableResult
    static func run(_ source: String) -> String? {
        let script: NSAppleScript
        if let cached = cache[source] {
            script = cached
        } else {
            guard let s = NSAppleScript(source: source) else { return nil }
            cache[source] = s
            script = s
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.stringValue ?? ""
    }
}

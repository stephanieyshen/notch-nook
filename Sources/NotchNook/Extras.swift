import AppKit
import IOKit.ps
import SwiftUI
import NotchNookCore

/// The Mac's own battery, checked every half minute (a cheap call).
@MainActor
final class MacBattery: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var charging = false
    var isLow: Bool { Battery.isLow(percent: percent, charging: charging) }

    private var ticker: Timer?

    init() {
        read()
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    func read() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let p = Int((Double(now) / Double(max) * 100).rounded())
            let c = (d[kIOPSIsChargingKey] as? Bool ?? false) || d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if p != percent { percent = p }
            if c != charging { charging = c }
            return
        }
        percent = nil   // a desktop Mac
    }
}

/// AirPods and Mac battery beside the AirPods button. Low levels turn blush.
struct BatteryBadges: View {
    @ObservedObject var airPods: AirPodsControl
    @ObservedObject var battery: MacBattery
    /// Makes room for the 4× button's note for a moment.
    var hidden = false

    var body: some View {
        if !hidden { badges }
    }

    private var badges: some View {
        HStack(spacing: 8) {
            if let level = airPods.battery {
                badge(symbol: "airpodspro", text: "\(level)%", low: level <= 20)
                    .help("\(airPods.name ?? "AirPods"): \(level)%")
            }
            if let level = battery.percent {
                badge(symbol: battery.charging ? "bolt.fill" : "laptopcomputer", text: "\(level)%", low: battery.isLow)
                    .help(battery.charging ? "Mac: \(level)%, charging" : "Mac: \(level)%")
            }
        }
    }

    private func badge(symbol: String, text: String, low: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .medium))
            Text(text).font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
        }
        .foregroundStyle(low ? Ink.blush.opacity(0.9) : Ink.paleBlue.opacity(0.6))
    }
}

/// A scratchpad that remembers what you jot down.
@MainActor
final class QuickNote: ObservableObject {
    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: "note.text") }
    }

    init() { text = UserDefaults.standard.string(forKey: "note.text") ?? "" }
}

struct NoteCard: View {
    @ObservedObject var note: QuickNote

    var body: some View {
        TextEditor(text: $note.text)
            .font(Storybook.font(14))
            .foregroundStyle(.white.opacity(0.88))
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05))
            )
            .overlay(alignment: .topLeading) {
                if note.text.isEmpty {
                    Text("jot something down…")
                        .font(Storybook.font(14).italic())
                        .foregroundStyle(.white.opacity(0.35))
                        .padding(.horizontal, 13).padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
            }
    }
}

import AppKit
import IOKit.ps
import SwiftUI
import NotchNookCore

/// The Mac's own battery, checked every half minute (a cheap call).
@MainActor
final class MacBattery: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var charging = false
    /// True for a few seconds after the charger goes in, for the little celebration by the notch.
    @Published private(set) var justPluggedIn = false
    private(set) var pluggedInAt = Date.distantPast
    var isLow: Bool { Battery.isLow(percent: percent, charging: charging) }

    private var ticker: Timer?
    private var onPower: Bool?
    private var celebration: DispatchWorkItem?

    init() {
        read()
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        // macOS says right away when the power source changes, so plugging in shows at once.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let battery = Unmanaged<MacBattery>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { battery.read() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }



    private func noticePower(_ now: Bool) {
        defer { onPower = now }
        if onPower != now { trace("battery: %@", now ? "on power" : "on battery") }
        guard Battery.justPluggedIn(was: onPower, now: now) else {
            if !now { celebration?.cancel(); justPluggedIn = false }
            return
        }
        pluggedInAt = Date()
        justPluggedIn = true
        celebration?.cancel()
        let done = DispatchWorkItem { [weak self] in self?.justPluggedIn = false }
        celebration = done
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: done)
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
            noticePower(d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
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

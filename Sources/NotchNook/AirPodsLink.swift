import Foundation
import IOBluetooth
import NotchNookCore

/// A direct Bluetooth control channel to the AirPods, for switching listening mode without
/// opening the Sound panel. Everything is async on the main run loop (IOBluetooth delivers
/// its callbacks there), so nothing blocks the UI.
@MainActor
final class AirPodsLink: NSObject, IOBluetoothL2CAPChannelDelegate {
    /// Called with each listening mode the AirPods report (after a switch, or when changed elsewhere).
    var onMode: ((Int) -> Void)?

    private var channel: IOBluetoothL2CAPChannel?
    private var ready = false
    private var queued: [[UInt8]] = []
    private var pending: (mode: Int, done: (Bool) -> Void)?

    /// Switches to `raw`; `done(true)` once the AirPods confirm, `done(false)` if they don't within a second.
    func set(_ raw: Int, on device: IOBluetoothDevice, done: @escaping (Bool) -> Void) {
        pending?.done(false)
        pending = (raw, done)
        send(AACP.setListeningMode(UInt8(raw)), to: device)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let p = self.pending, p.mode == raw else { return }
            self.pending = nil
            trace("direct switch to %d: no confirmation from the AirPods", raw)
            p.done(false)
        }
    }

    private func send(_ packet: [UInt8], to device: IOBluetoothDevice) {
        if ready, let channel { write(packet, on: channel); return }
        queued.append(packet)
        guard channel == nil else { return }   // already opening
        var opened: IOBluetoothL2CAPChannel?
        let status = device.openL2CAPChannelAsync(&opened, withPSM: AACP.psm, delegate: self)
        trace("opening direct channel: IOReturn %d", status)
        if status == kIOReturnSuccess { channel = opened } else { fail() }
    }

    private func write(_ packet: [UInt8], on channel: IOBluetoothL2CAPChannel) {
        var bytes = packet
        let status = channel.writeAsync(&bytes, length: UInt16(bytes.count), refcon: nil)
        if status != kIOReturnSuccess { trace("direct write failed: IOReturn %d", status) }
    }

    private func fail() {
        channel = nil
        ready = false
        queued = []
        if let p = pending { pending = nil; p.done(false) }
    }

    // MARK: IOBluetoothL2CAPChannelDelegate (main thread)

    nonisolated func l2capChannelOpenComplete(_ l2capChannel: IOBluetoothL2CAPChannel!, status error: IOReturn) {
        MainActor.assumeIsolated {
            trace("direct channel open: IOReturn %d", error)
            guard error == kIOReturnSuccess, let l2capChannel else { fail(); return }
            channel = l2capChannel
            ready = true
            write(AACP.handshake, on: l2capChannel)
            write(AACP.requestNotifications, on: l2capChannel)
            for p in queued { write(p, on: l2capChannel) }
            queued = []
        }
    }

    nonisolated func l2capChannelData(_ l2capChannel: IOBluetoothL2CAPChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        let packet = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        MainActor.assumeIsolated {
            guard let raw = AACP.listeningMode(in: packet).map(Int.init) else { return }
            trace("AirPods report listening mode %d", raw)
            onMode?(raw)
            if let p = pending, p.mode == raw { pending = nil; p.done(true) }
        }
    }

    nonisolated func l2capChannelClosed(_ l2capChannel: IOBluetoothL2CAPChannel!) {
        MainActor.assumeIsolated {
            trace("direct channel closed")
            fail()
        }
    }
}

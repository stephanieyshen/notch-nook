import IOBluetooth
import NotchNookCore

/// Noise control for connected AirPods.
///
/// macOS has no public API for this, so it uses IOBluetoothDevice's private `listeningMode`
/// property (the one Control Center uses), reached through KVC and guarded with
/// `responds(to:)` so a future macOS without it just hides the button.
@MainActor
final class AirPodsControl: ObservableObject {
    @Published private(set) var name: String?
    @Published private(set) var modes: [ListeningMode] = []
    @Published private(set) var mode: ListeningMode?

    private var device: IOBluetoothDevice?

    /// Look for connected headphones with noise control. Cheap; call when the drawer opens.
    func refresh() {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        for d in paired where d.isConnected() {
            let available = ListeningMode.available(
                anc: Self.int(d, "isANCSupported") == 1,
                transparency: Self.int(d, "isTransparencySupported") == 1,
                productID: Self.int(d, "productID") ?? 0
            )
            guard !available.isEmpty else { continue }
            device = d
            name = d.name
            modes = available
            mode = Self.int(d, "listeningMode").flatMap(ListeningMode.init(rawValue:))
            return
        }
        device = nil
        name = nil
        modes = []
        mode = nil
    }

    func set(_ newMode: ListeningMode) {
        guard let device, (device as NSObject).responds(to: NSSelectorFromString("setListeningMode:")) else { return }
        (device as NSObject).setValue(NSNumber(value: newMode.rawValue), forKey: "listeningMode")
        mode = newMode
    }

    private static func int(_ device: IOBluetoothDevice, _ key: String) -> Int? {
        let obj = device as NSObject
        guard obj.responds(to: NSSelectorFromString(key)) else { return nil }
        return (obj.value(forKey: key) as? NSNumber)?.intValue
    }
}

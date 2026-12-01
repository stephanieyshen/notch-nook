/// AirPods noise-control modes, as the Bluetooth stack numbers them.
public enum ListeningMode: Int, CaseIterable, Sendable {
    case off = 1
    case noiseCancellation = 2
    case transparency = 3
    case adaptive = 4

    public var name: String {
        switch self {
        case .off: "Off"
        case .noiseCancellation: "Noise Cancellation"
        case .transparency: "Transparency"
        case .adaptive: "Adaptive"
        }
    }

    /// Models known to support Adaptive (AirPods Pro 2, Lightning and USB-C).
    public static let adaptiveProductIDs: Set<Int> = [0x2014, 0x2024]

    /// The modes a pair supports, in Control Center's order. Empty if it has no noise control.
    public static func available(anc: Bool, transparency: Bool, productID: Int) -> [ListeningMode] {
        guard anc || transparency else { return [] }
        var modes: [ListeningMode] = [.off]
        if transparency { modes.append(.transparency) }
        if anc && transparency && adaptiveProductIDs.contains(productID) { modes.append(.adaptive) }
        if anc { modes.append(.noiseCancellation) }
        return modes
    }
}

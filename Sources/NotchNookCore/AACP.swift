/// The small control protocol AirPods speak over Bluetooth L2CAP (PSM 0x1001), as documented by
/// open-source projects. Undocumented by Apple, so it may change.
public enum AACP {
    public static let psm: UInt16 = 0x1001

    /// Sent first after the channel opens.
    public static let handshake: [UInt8] = [0x00, 0x00, 0x04, 0x00, 0x01, 0x00, 0x02, 0x00,
                                            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
    /// Asks the AirPods to report changes (so we hear back the mode they switched to).
    public static let requestNotifications: [UInt8] = [0x04, 0x00, 0x04, 0x00, 0x0F, 0x00, 0xFF, 0xFF, 0xFF, 0xFF]

    private static let controlHeader: [UInt8] = [0x04, 0x00, 0x04, 0x00, 0x09, 0x00]
    private static let listeningModeID: UInt8 = 0x0D

    /// Control command setting the listening mode (1 off, 2 noise cancellation, 3 transparency, 4 adaptive).
    public static func setListeningMode(_ raw: UInt8) -> [UInt8] {
        controlHeader + [listeningModeID, raw, 0x00, 0x00, 0x00]
    }

    /// The listening mode in a packet from the AirPods, if it's a listening-mode report.
    public static func listeningMode(in packet: [UInt8]) -> UInt8? {
        let prefix = controlHeader + [listeningModeID]
        guard packet.count > prefix.count, Array(packet.prefix(prefix.count)) == prefix else { return nil }
        return packet[prefix.count]
    }
}

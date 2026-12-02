/// Finding the listening-mode buttons in the Sound menu-bar panel, from its rows in order.
public enum SoundPanel {
    public struct Row: Equatable, Sendable {
        public let role: String
        public let title: String
        public init(role: String, title: String) { self.role = role; self.title = title }
    }

    /// Index of the `mode` checkbox inside the "Listening Mode" section. Other sections have
    /// their own "Off"/"On" (e.g. Conversation Awareness), so the search stops at the next heading.
    public static func modeIndex(_ mode: String, in rows: [Row]) -> Int? {
        guard let start = rows.firstIndex(where: { $0.role == "AXHeading" && $0.title == "Listening Mode" })
        else { return nil }
        for i in rows.indices where i > start {
            if rows[i].role == "AXHeading" { return nil }
            if rows[i].role == "AXCheckBox" && rows[i].title == mode { return i }
        }
        return nil
    }
}

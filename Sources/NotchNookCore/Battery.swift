/// Reading battery levels for the drawer.
public enum Battery {
    /// The level to show for headphones, from IOBluetooth's per-part percentages (0 = unknown).
    /// One-piece headphones report `single`; earbuds report each bud, and the lower one is shown.
    public static func headphoneLevel(left: Int, right: Int, single: Int, combined: Int) -> Int? {
        if single > 0 { return single }
        if combined > 0 { return combined }
        let buds = [left, right].filter { $0 > 0 }
        return buds.min()
    }

    /// Low enough that the pet gets sleepy: 20% or less and not plugged in.
    public static func isLow(percent: Int?, charging: Bool) -> Bool {
        guard let percent else { return false }
        return percent <= 20 && !charging
    }

    /// The charger just went in: on power now, and known to have been off it before
    /// (not just the first reading at launch).
    public static func justPluggedIn(was: Bool?, now: Bool) -> Bool {
        was == false && now
    }
}

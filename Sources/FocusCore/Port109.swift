import Foundation

// FOCUS Mac 1.0.9 — preferences added with the Windows 1.8.x/1.9.x port.
public extension Preferences {
    /// Windows 1.9.0 "FontChoice": round, pretendard, myeongjo, d2coding, orbit, galmuri ("" = round).
    var fontChoice: String {
        get { raw.str("FontChoice") ?? "" }
        set { raw.setStr("FontChoice", newValue) }
    }
}

public extension Preferences {
    /// Mac menu bar: short form ("F 2/5", timer only) for MacBooks with a notch.
    var menuCompact: Bool {
        get { raw.bool("MacMenuCompact") ?? false }
        set { raw.setBool("MacMenuCompact", newValue) }
    }
}

/// FOCUS Mac 1.0.9 — the one-line menu bar text (like the Windows status strip).
public enum MenuBarText {
    /// Five-cell progress bar drawn with text ("▮▮▮▯▯"), since menu bar items are one colour.
    public static func cells(_ progress: Double, count: Int = 5) -> String {
        let filled = min(count, max(0, Int((progress * Double(count)).rounded())))
        return String(repeating: "▮", count: filled) + String(repeating: "▯", count: count - filled)
    }

    /// "1:20" (hours:minutes) or "35분".
    public static func until(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded(.up)))
        return minutes >= 60 ? String(format: "%d:%02d", minutes / 60, minutes % 60) : "\(minutes)분"
    }

    public static func short(_ title: String, _ limit: Int = 10) -> String {
        title.count <= limit ? title : String(title.prefix(limit - 1)) + "…"
    }

    /// Picks the full line, then shorter ones, so macOS never hides the item behind the notch.
    public static func fit(_ candidates: [String], limit: Int = 26) -> String {
        candidates.first { $0.count <= limit } ?? candidates.last ?? ""
    }
}

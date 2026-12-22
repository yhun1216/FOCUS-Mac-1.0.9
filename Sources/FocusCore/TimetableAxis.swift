import Foundation

/// Common closed hours use a shorter display band. The reversible mapping
/// keeps dragging, resizing and the live time line on the same clock.
public struct TimetableAxis {
    public let compressed: Set<Int>
    public init(compressed: Set<Int> = []) { self.compressed = compressed }
    private func scale(_ hour: Int) -> Double { compressed.contains(hour) ? 0.24 : 1 }
    public func position(_ minute: Double) -> Double {
        let m = min(1440, max(0, minute))
        let h = min(24, Int(m / 60))
        let prefix = (0..<h).reduce(0.0) { $0 + 60 * scale($1) }
        return prefix + (m - Double(h * 60)) * scale(h)
    }
    public func minute(_ position: Double) -> Double {
        var p = max(0, position)
        for h in 0..<24 {
            let span = 60 * scale(h)
            if p < span { return Double(h * 60) + p / scale(h) }
            p -= span
        }
        return 1440
    }
    public var length: Double { position(1440) }
}

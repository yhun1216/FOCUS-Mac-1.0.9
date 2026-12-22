import Foundation

/// Group consecutive valid ten-minute starting points into a single choice.
public enum SeatOptions {
    public struct Seat: Identifiable {
        public let first: Date
        public let last: Date
        public let duration: Int
        public var id: Date { first }
        public var end: Date { last.addingMinutes(duration) }
        public var suggested: Date {
            first.addingMinutes(Int(last.timeIntervalSince(first) / 1200) * 10)
        }
    }
    public static func build(day: Date, minutes: Int, allowed: (Date) -> Bool) -> [Seat] {
        guard minutes > 0, minutes <= 1020 else { return [] }
        var result: [Seat] = []
        var first: Date?
        var last: Date?
        for m in stride(from: 360, through: 1380 - minutes, by: 10) {
            let at = day.startOfDay.addingMinutes(m)
            if allowed(at) {
                if first == nil { first = at }
                last = at
            } else if let a = first, let b = last {
                result.append(Seat(first: a, last: b, duration: minutes))
                first = nil; last = nil
            }
        }
        if let a = first, let b = last { result.append(Seat(first: a, last: b, duration: minutes)) }
        return result
    }
    public static func recommend(_ seats: [Seat]) -> [Date] {
        let grouped = Dictionary(grouping: seats, by: { $0.first.startOfDay })
        return grouped.values.compactMap { list in
            list.max { a, b in
                score(a) < score(b)
            }
        }.sorted { score($0) > score($1) }.prefix(3).map(\.suggested)
    }
    private static func score(_ seat: Seat) -> Double {
        seat.end.timeIntervalSince(seat.first)/60 - (seat.suggested.timeOfDayMinutes < 720 ? 60 : 0)
    }
}

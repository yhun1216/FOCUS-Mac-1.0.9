import Foundation

// FOCUS Mac 1.0.9 — Windows 1.7.0 "좌석 선택" re-planning geometry (SeatPlanner.cs).
// Pure: free intervals for one item and the ⭐ recommendations. Times snap to 10 minutes.
public enum SeatPlanner {
    public static let snap = 10

    public struct Gap: Equatable {
        public var start: Date
        public var end: Date
        public var fits: Bool
        public init(start: Date, end: Date, fits: Bool) {
            self.start = start
            self.end = end
            self.fits = fits
        }
        public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    public struct Star: Equatable {
        public var start: Date
        public var end: Date
        public var why: String
        public var score: Int
    }

    public struct DayInfo {
        public var day: Date
        public var gaps: [Gap]
        public var wake: Date?
        public var load: Int
        public var goal: Int
        public init(day: Date, gaps: [Gap], wake: Date?, load: Int, goal: Int) {
            self.day = day
            self.gaps = gaps
            self.wake = wake
            self.load = load
            self.goal = goal
        }
    }

    private static var step: TimeInterval { TimeInterval(snap * 60) }

    // Snapped on the local wall clock (seconds since local midnight), like Windows DateTime ticks.
    public static func ceil(_ t: Date) -> Date {
        let day = t.startOfDay
        let s = t.timeIntervalSince(day)
        let r = s.truncatingRemainder(dividingBy: step)
        return r < 0.0005 ? t : day.addingTimeInterval(s - r + step)
    }

    public static func floor(_ t: Date) -> Date {
        let day = t.startOfDay
        let s = t.timeIntervalSince(day)
        return day.addingTimeInterval(s - s.truncatingRemainder(dividingBy: step))
    }

    public static func round(_ t: Date) -> Date {
        let down = floor(t)
        return t.timeIntervalSince(down) * 2 >= step ? down.addingTimeInterval(step) : down
    }

    /// Free intervals between open and close, outside `busy` (already padded with rest).
    /// Gaps shorter than `shortest` minutes are dropped; `fits` = the item fits.
    public static func gaps(open: Date, close: Date, minutes: Int, busy: [(start: Date, end: Date)], shortest: Int = 20) -> [Gap] {
        var list: [Gap] = []
        if close <= open || minutes <= 0 { return list }
        func add(_ a: Date, _ z: Date) {
            let m = z.timeIntervalSince(a) / 60
            if m >= Double(shortest) { list.append(Gap(start: a, end: z, fits: m >= Double(minutes))) }
        }
        var cursor = ceil(open)
        let sorted = busy.filter { $0.end > $0.start && $0.end > open && $0.start < close }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        for b in sorted {
            if cursor >= close { break }
            if b.start > cursor { add(cursor, min(b.start, close)) }
            if b.end > cursor { cursor = ceil(b.end) }
        }
        if cursor < close { add(cursor, close) }
        return list
    }

    /// Where a click (or typed time) lands inside a gap, or nil if it cannot fit.
    public static func fit(_ gap: Gap, wanted: Date, minutes: Int) -> Date? {
        if !gap.fits { return nil }
        let latest = floor(gap.end.addingMinutes(-minutes))
        if latest < gap.start { return nil }
        var at = round(wanted)
        if at < gap.start { at = ceil(gap.start) }
        if at > latest { at = latest }
        return at >= gap.start && at.addingMinutes(minutes) <= gap.end ? at : nil
    }

    /// ⭐ rules: ① long free time ② centered, so the gap before/after is even
    /// ③ afternoon before morning ④ not within 30 minutes of waking up
    /// ⑤ items with a deadline: the day before the deadline or earlier first,
    ///    exams: no late evening on the eve ⑥ at most one per day, up to `max`.
    public static func stars(_ days: [DayInfo], minutes: Int, cutoff: Date?, exam: Bool, max limit: Int = 3) -> [Star] {
        var best: [Star] = []
        for d in days {
            var top: Star?
            let noon = d.day.startOfDay.addingHours(12)
            for g in d.gaps where g.fits {
                var lo = ceil(g.start)
                if let w = d.wake, w.addingMinutes(30) > lo { lo = ceil(w.addingMinutes(30)) }
                let hi = floor(g.end.addingMinutes(-minutes))
                if hi < lo { continue }
                let from = lo < noon && hi >= noon ? noon : lo
                var at = round(from.addingTimeInterval(hi.timeIntervalSince(from) / 2))
                if at < from { at = from }
                if at > hi { at = hi }
                let before = Int(at.timeIntervalSince(g.start) / 60)
                let after = Int(g.end.timeIntervalSince(at.addingMinutes(minutes)) / 60)
                let buffer = Swift.max(0, Swift.min(before, after))
                let free = g.minutes
                let morning = at < noon
                let early = cutoff.map { d.day.startOfDay < $0.startOfDay } ?? false
                let lateEve = exam && cutoff.map { d.day.startOfDay == $0.startOfDay.addingDays(-1) && at.addingMinutes(minutes) > d.day.startOfDay.addingHours(22) } == true
                let over = d.goal > 0 && d.load + minutes > d.goal
                // Recommendations keep ≥30 minutes before/after when they can (seats picked by hand don't).
                var score = Swift.min(free, 300) + 2 * Swift.min(buffer, 60) + (buffer >= 30 ? 100 : 0)
                score += (morning ? -240 : 0) + (early ? 300 : 0) - (lateEve ? 200 : 0) - (over ? 150 : 0)
                var why = ["빈 시간 " + WorkloadPlan.duration(free), "앞뒤 여유 \(buffer)분", morning ? "오전" : "오후"]
                if cutoff != nil { why.append(early ? "마감 전날까지" : "마감 당일") }
                if over { why.append("하루 목표 넘음") }
                if top == nil || score > top!.score {
                    top = Star(start: at, end: at.addingMinutes(minutes), why: why.joined(separator: " · "), score: score)
                }
            }
            if let top { best.append(top) }
        }
        return Array(best.sorted { $0.score != $1.score ? $0.score > $1.score : $0.start < $1.start }.prefix(limit))
    }
}

public extension RecoveryPlanner {
    /// Busy time for the seat planner: every reservation except the items being moved,
    /// study ones padded by `gap` minutes (Windows RecoveryPlanner.Busy).
    static func busy(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], from: Date, until: Date, liveEnd: Date?,
                     moving: Set<String>, gap: Int) -> [(start: Date, end: Date)] {
        let sources = RecoveryPlanner.sources(tasks, includeLife: true).filter { !moving.contains($0.key) }
        return makeReserved(tasks, sources, blocks, from, until, liveEnd).map { r in
            (r.start.addingMinutes(r.study ? -gap : 0), r.end.addingMinutes(r.study ? gap : 0))
        }
    }
}

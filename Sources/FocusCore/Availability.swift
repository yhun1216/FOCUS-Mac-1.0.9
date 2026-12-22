import Foundation

// MARK: - AvailabilityOccurrences

/// A real calendar occurrence retains its full span, including midnight.
public enum AvailabilityOccurrences {
    public struct Occurrence: Equatable {
        public var title: String
        public var start: Date
        public var end: Date

        public init(title: String, start: Date, end: Date) {
            self.title = title
            self.start = start
            self.end = end
        }
    }

    public static func between(_ blocks: [UnavailableBlock], _ from: Date, _ until: Date) -> [Occurrence] {
        if until <= from { return [] }
        var result: [Occurrence] = []
        for block in blocks where block.isValid {
            var day = from.startOfDay
            if block.endMinute < block.startMinute {
                day = day.addingDays(-1)
            }
            let overrides = block.bedtimeOverrides
            while day < until {
                if block.matches(day) {
                    var a = day.addingMinutes(block.startMinute)
                    var z = day.addingMinutes(block.endMinute + (block.endMinute < block.startMinute ? 1440 : 0))
                    if let wake = block.wakeOverrides[Fmt.dayKey.string(from: day)], wake > z { z = wake }
                    if let shifted = overrides[Fmt.dayKey.string(from: day)], shifted > a {
                        a = shifted
                    }
                    if z > a && z > from && a < until {
                        result.append(Occurrence(title: block.title, start: a, end: z))
                    }
                }
                day = day.addingDays(1)
            }
        }
        return result
    }

    /// Display-only merge of touching equal-title pieces split at midnight.
    public static func forTimetable(_ blocks: [UnavailableBlock], _ from: Date, _ until: Date) -> [Occurrence] {
        let all = between(blocks, from, until)
        var titles: [String] = []
        var groups: [String: [Occurrence]] = [:]
        for o in all {
            if groups[o.title] == nil { titles.append(o.title) }
            groups[o.title, default: []].append(o)
        }
        var result: [Occurrence] = []
        for title in titles {
            let sorted = (groups[title] ?? []).enumerated().sorted { x, y in
                if x.element.start != y.element.start { return x.element.start < y.element.start }
                if x.element.end != y.element.end { return x.element.end < y.element.end }
                return x.offset < y.offset
            }.map { $0.element }
            var pending: Occurrence?
            for next in sorted {
                if var p = pending, p.end == next.start, next.start.timeOfDaySeconds == 0 {
                    p.end = next.end
                    pending = p
                } else {
                    if let p = pending { result.append(p) }
                    pending = next
                }
            }
            if let p = pending { result.append(p) }
        }
        return result.enumerated().sorted { x, y in
            if x.element.start != y.element.start { return x.element.start < y.element.start }
            if x.element.end != y.element.end { return x.element.end < y.element.end }
            return x.offset < y.offset
        }.map { $0.element }
    }
}

// MARK: - StudyAvailability

public enum StudyAvailability {
    public struct BlockSlice: Equatable {
        public var title: String
        /// Minutes after the day's start (midnight, or 06:00 for study slices).
        public var start: Int
        public var end: Int

        public init(title: String, start: Int, end: Int) {
            self.title = title
            self.start = start
            self.end = end
        }
    }

    public static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private static func sortSlices(_ list: [BlockSlice]) -> [BlockSlice] {
        list.enumerated().sorted { x, y in
            if x.element.start != y.element.start { return x.element.start < y.element.start }
            if x.element.end != y.element.end { return x.element.end < y.element.end }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Civil-day slices (midnight to midnight), including the previous night's tail.
    public static func slices(_ blocks: [UnavailableBlock], _ dayIn: Date) -> [BlockSlice] {
        let day = dayIn.startOfDay
        let end = day.addingDays(1)
        let list = AvailabilityOccurrences.between(blocks, day, end).map { x -> BlockSlice in
            let s = x.start > day ? x.start : day
            let e = x.end < end ? x.end : end
            return BlockSlice(title: x.title, start: Int(s.timeIntervalSince(day) / 60), end: Int(e.timeIntervalSince(day) / 60))
        }
        return sortSlices(list)
    }

    public struct BedtimeChange: Equatable {
        public var blocks: [UnavailableBlock]
        public var details: [String]
    }

    /// One-off later bedtime: override keyed by the original date.
    public static func delaySleep(_ blocks: [UnavailableBlock], _ now: Date, _ bedtime: Date) -> BedtimeChange {
        var copy = blocks
        var details: [String] = []
        if bedtime <= now || bedtime > now.addingDays(1) {
            return BedtimeChange(blocks: copy, details: details)
        }
        let otherWords = ["알바", "근무", "수업", "시험", "이동", "회의", "직장", "work", "class", "shift"]
        let sleepWords = ["취침", "수면", "잠자", "자는", "sleep", "bedtime"]
        for i in copy.indices where copy[i].isValid {
            let title = copy[i].title
            let lower = title.lowercased()
            let other = otherWords.contains { lower.contains($0.lowercased()) }
            let named = sleepWords.contains { lower.contains($0.lowercased()) }
            let block = copy[i]
            let night = block.startMinute >= 1200 && block.endMinute <= 600 && block.endMinute < block.startMinute
            if other || !(named || night) { continue }
            var overrides = block.bedtimeOverrides
            var day = now.startOfDay.addingDays(-1)
            while day <= bedtime.startOfDay {
                defer { day = day.addingDays(1) }
                if !block.matches(day) { continue }
                let a = day.addingMinutes(block.startMinute)
                let z = day.addingMinutes(block.endMinute + (block.endMinute < block.startMinute ? 1440 : 0))
                let key = Fmt.dayKey.string(from: day)
                if z <= now || (overrides[key] == nil && a >= bedtime) { continue }
                if bedtime <= a {
                    overrides[key] = nil
                } else {
                    overrides[key] = bedtime
                }
                let newStart = bedtime > a ? bedtime : a
                let after = newStart < z ? Fmt.monthDayTime.string(from: newStart) + "–" + Fmt.monthDayTime.string(from: z) : "해당 회차의 남은 불가 시간 해제"
                details.append("\(title) · \(Fmt.monthDayTime.string(from: a))–\(Fmt.monthDayTime.string(from: z)) → \(after)")
            }
            copy[i].bedtimeOverrides = overrides
        }
        return BedtimeChange(blocks: copy, details: details)
    }

    /// Blocked intervals of a study day as minutes from 06:00.
    public static func studySlices(_ blocks: [UnavailableBlock], _ day: Date) -> [BlockSlice] {
        var result: [BlockSlice] = []
        for s in slices(blocks, day.startOfDay) where s.end > 360 {
            result.append(BlockSlice(title: s.title, start: max(360, s.start) - 360, end: s.end - 360))
        }
        for s in slices(blocks, day.startOfDay.addingDays(1)) where s.start < 360 {
            result.append(BlockSlice(title: s.title, start: 1080 + s.start, end: 1080 + min(360, s.end)))
        }
        return sortSlices(result)
    }

    public static func studyClock(_ minute: Int) -> String {
        let physical = minute + 360
        return (physical >= 1440 ? "다음 날 " : "") + clock(physical % 1440)
    }

    /// Free minutes of a 06:00 study day (today: from now).
    public static func availableMinutes(_ blocks: [UnavailableBlock], _ day: Date, _ now: Date) -> Int {
        var cutoff = 0
        if day.startOfDay == StudyTime.studyDay(now) {
            let exact = now.timeIntervalSince(StudyTime.dayStart(day)) / 60
            cutoff = clamp(Int(exact.rounded(.up)), 0, 1440)
        }
        return freeMinutes(studySlices(blocks, day), cutoff)
    }

    /// 06:00–23:00 planning window minus blocks, minus a 60-minute margin.
    public static func planningAvailableMinutes(_ blocks: [UnavailableBlock], _ dayIn: Date, _ now: Date) -> Int {
        let day = dayIn.startOfDay
        let start = day == now.startOfDay ? max(360, Int(now.timeOfDayMinutes.rounded(.up))) : 360
        if start >= 1380 { return 0 }
        let clipped = slices(blocks, day).filter { $0.end > start && $0.start < 1380 }.map {
            BlockSlice(title: $0.title, start: max(start, $0.start), end: min(1380, $0.end))
        }
        return max(0, freeMinutes(clipped, start) - 60)
    }

    public static func calendarAvailableMinutes(_ blocks: [UnavailableBlock], _ day: Date, _ now: Date) -> Int {
        let cutoff = day.startOfDay == now.startOfDay ? Int(now.timeOfDayMinutes.rounded(.up)) : 0
        return freeMinutes(slices(blocks, day), cutoff)
    }

    private static func freeMinutes(_ slices: [BlockSlice], _ cutoff: Int) -> Int {
        var unavailable = 0
        var end = cutoff
        for slice in slices {
            let start = max(cutoff, slice.start)
            if slice.end <= start { continue }
            if slice.end > end {
                unavailable += slice.end - max(start, end)
                end = slice.end
            }
        }
        return max(0, 1440 - cutoff - unavailable)
    }

    /// 0 = Sunday … 6 = Saturday → "일", "월", …
    public static func dayLabel(_ weekday: Int) -> String {
        switch weekday {
        case 1: return "월"
        case 2: return "화"
        case 3: return "수"
        case 4: return "목"
        case 5: return "금"
        case 6: return "토"
        default: return "일"
        }
    }

    /// Card line of the unavailable list (§3.16):
    /// "{yyyy.MM.dd | 매일 | 매주 월 · 수} | HH:mm–HH:mm[ (다음 날까지)]".
    public static func describe(_ block: UnavailableBlock) -> String {
        var when: String
        if let d = block.date {
            when = Fmt.ymd.string(from: d)
            if let through = block.throughDate, through.startOfDay != d.startOfDay {
                when += "–" + Fmt.ymd.string(from: through)
            }
        } else if Set(block.days).count == 7 {
            when = "매일"
        } else {
            let order = [1, 2, 3, 4, 5, 6, 0]
            when = "매주 " + order.filter { block.days.contains($0) }.map(dayLabel).joined(separator: " · ")
        }
        let overnight = block.endMinute < block.startMinute
        return when + " | " + clock(block.startMinute) + "–" + clock(block.endMinute) + (overnight ? " (다음 날까지)" : "")
    }
}

// MARK: - Academic profile (AcademicProfile.cs)

public struct AcademicPeriod: Identifiable, Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    /// Inclusive date range (학기 or 방학).
    public init(id: String = newId(), title: String, start: Date, end: Date, vacation: Bool = false, subjects: [String] = [], goals: [String: Int] = [:]) {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setStr("Title", title)
        o.setRequiredDate("Start", start.startOfDay)
        o.setRequiredDate("End", end.startOfDay)
        o.setBool("Vacation", vacation)
        o.setStrings("Subjects", subjects)
        o["Goals"] = .object(JSONObject())
        raw = o
        self.goals = goals
    }

    public var id: String {
        get { raw.str("Id") ?? "" }
        set { raw.setStr("Id", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var start: Date? {
        get { raw.date("Start") }
        set { raw.setRequiredDate("Start", newValue) }
    }

    public var end: Date? {
        get { raw.date("End") }
        set { raw.setRequiredDate("End", newValue) }
    }

    public var vacation: Bool {
        get { raw.bool("Vacation") ?? false }
        set { raw.setBool("Vacation", newValue) }
    }

    public var subjects: [String] {
        get { raw.strings("Subjects") }
        set { raw.setStrings("Subjects", newValue) }
    }

    public var goals: [String: Int] {
        get {
            var d: [String: Int] = [:]
            for p in raw["Goals"]?.objectValue?.pairs ?? [] {
                if let v = p.value.intValue { d[p.key] = v }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .int(Int64($0.value))) }
            raw["Goals"] = .object(JSONObject(pairs))
        }
    }

    public func covers(_ day: Date) -> Bool {
        guard let s = start, let e = end else { return false }
        return s.startOfDay <= day.startOfDay && day.startOfDay <= e.startOfDay
    }

    public var isValid: Bool {
        guard let s = start, let e = end else { return false }
        return !id.trimmingCharacters(in: .whitespaces).isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && e.startOfDay >= s.startOfDay
    }
}

public struct AcademicEvent: Identifiable, Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    /// Exact civil interval; `end` is exclusive.
    public init(id: String = newId(), title: String, start: Date, end: Date, blockStudy: Bool = true, allDay: Bool = true) {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setStr("Title", title)
        o.setRequiredDate("Start", start)
        o.setRequiredDate("End", end)
        o.setBool("BlockStudy", blockStudy)
        o.setBool("AllDay", allDay)
        raw = o
    }

    public var id: String {
        get { raw.str("Id") ?? "" }
        set { raw.setStr("Id", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var start: Date? {
        get { raw.date("Start") }
        set { raw.setRequiredDate("Start", newValue) }
    }

    public var end: Date? {
        get { raw.date("End") }
        set { raw.setRequiredDate("End", newValue) }
    }

    public var blockStudy: Bool {
        get { raw.bool("BlockStudy") ?? true }
        set { raw.setBool("BlockStudy", newValue) }
    }

    public var allDay: Bool {
        get { raw.bool("AllDay") ?? true }
        set { raw.setBool("AllDay", newValue) }
    }

    public var isValid: Bool {
        guard let s = start, let e = end else { return false }
        return !id.trimmingCharacters(in: .whitespaces).isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && e > s
    }

    public func covers(_ day: Date) -> Bool {
        guard let s = start, let e = end else { return false }
        return s < day.startOfDay.addingDays(1) && e > day.startOfDay
    }

    /// Unavailable blocks equivalent to this event (when it blocks study).
    public func blocks() -> [UnavailableBlock] {
        guard isValid, blockStudy, let s = start, let e = end else { return [] }
        let startMinute = Int(s.timeOfDayMinutes)
        let endMinute = Int(e.timeOfDayMinutes)
        if s.startOfDay == e.startOfDay {
            return [UnavailableBlock(title: title, date: s.startOfDay, startMinute: startMinute, endMinute: endMinute)]
        }
        var result: [UnavailableBlock] = []
        var a = s.startOfDay
        let z = e.startOfDay
        if s.timeOfDaySeconds != 0 {
            result.append(UnavailableBlock(title: title, date: a, startMinute: startMinute, endMinute: 1440))
            a = a.addingDays(1)
        }
        if a < z {
            result.append(UnavailableBlock(title: title, date: a, through: z.addingDays(-1), startMinute: 0, endMinute: 1440))
        }
        if e.timeOfDaySeconds > 0 {
            result.append(UnavailableBlock(title: title, date: z, startMinute: 0, endMinute: endMinute))
        }
        return result
    }
}

public enum AcademicProfile {
    /// Vacation first, then the active term, then any covering term.
    public static func period(_ p: Preferences, _ day: Date) -> AcademicPeriod? {
        let periods = p.academicPeriods
        if let v = periods.first(where: { $0.vacation && $0.covers(day) }) { return v }
        if let active = p.activeTermId, let t = periods.first(where: { $0.id == active && $0.covers(day) }) { return t }
        return periods.first { !$0.vacation && $0.covers(day) }
    }

    /// 시험기간 모드.
    public static func examMode(_ p: Preferences, _ day: Date) -> Bool {
        guard p.examPeriodEnabled, let a = p.examPeriodStart, let z = p.examPeriodEnd else { return false }
        return a.startOfDay <= day.startOfDay && day.startOfDay <= z.startOfDay
    }
}

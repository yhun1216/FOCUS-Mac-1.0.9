import Foundation

// FOCUS Mac 1.0.9 — Windows 1.7.4/1.7.5 밤샘 걱정 피드백 and automatic late-night detection
// (NightMode.cs: Check, Detect, Merge, Morning, Evening, Period, NextDay, ExamEves).
public extension NightRecord {
    var wakeAt: Date? { wake ?? originalWake }

    var sleepHours: Double? {
        guard let w = wakeAt, w > bedtime else { return nil }
        return w.timeIntervalSince(bedtime) / 3600
    }

    init(day: Date, bedtime: Date, originalWake: Date?, auto: Bool) {
        self.init(day: day, bedtime: bedtime, originalBedtime: nil, originalWake: originalWake, wake: nil)
        self.auto = auto
    }
}

public enum NightCare {
    /// 0 = nothing to say, 1 = gentle (2 nights in 7 days), 2 = concern (3+ or two in a row).
    public struct Concern: Equatable {
        public var level: Int
        public var lastWeek: Int
        public var backToBack: Bool
        public var averageSleep: Double?
    }

    public struct Care: Equatable {
        public var level: Int
        public var title: String
        public var body: String
        public var detail: String?
    }

    public struct Recovery: Equatable {
        public var afterNight: Int
        public var usual: Int
        public var drop: Double
    }

    public static let autoSleepHours = 6.0
    public static let shortSleep = 5.0

    public static func between(_ nights: [NightRecord], _ from: Date, _ to: Date) -> [NightRecord] {
        let a = from.startOfDay
        let b = to.startOfDay
        return nights.filter { $0.day.startOfDay >= a && $0.day.startOfDay <= b }.sorted { $0.day < $1.day }
    }

    public static func check(_ nights: [NightRecord], _ today: Date) -> Concern {
        let week = between(nights, today.startOfDay.addingDays(-6), today)
        let days = Array(Set(week.map { $0.day.startOfDay })).sorted()
        let backToBack = zip(days, days.dropFirst()).contains { abs($1.timeIntervalSince($0) - 86400) < 7200 }
        let sleeps = week.compactMap(\.sleepHours)
        let level = days.count >= 3 || backToBack ? 2 : days.count == 2 ? 1 : 0
        return Concern(level: level, lastWeek: days.count, backToBack: backToBack,
                       averageSleep: sleeps.isEmpty ? nil : sleeps.reduce(0, +) / Double(sleeps.count))
    }

    public static func isShort(_ n: NightRecord) -> Bool {
        (n.sleepHours ?? .infinity) <= shortSleep
    }

    /// Average clock time of bedtimes (minutes after midnight), or nil.
    public static func averageBedtime(_ nights: [NightRecord]) -> Int? {
        guard !nights.isEmpty else { return nil }
        let minutes = nights.map { $0.bedtime.timeIntervalSince($0.day.startOfDay) / 60 }
        let average = minutes.reduce(0, +) / Double(minutes.count)
        return Int(average.rounded()) % 1440
    }

    /// Same sleep detection as Windows StudyAvailability.NightSleep.
    public static func isNightSleep(_ block: UnavailableBlock) -> Bool {
        let title = block.title.lowercased()
        let other = ["알바", "근무", "수업", "시험", "이동", "회의", "직장", "work", "class", "shift"].contains { title.contains($0) }
        let named = ["취침", "수면", "잠자", "자는", "sleep", "bedtime"].contains { title.contains($0) }
        let night = block.startMinute >= 1200 && block.endMinute <= 600 && block.endMinute < block.startMinute
        return block.isValid && !other && (named || night)
    }

    /// The planned night after `day` (study day), joining touching pieces.
    public static func nightOf(_ blocks: [UnavailableBlock], _ day: Date) -> (start: Date, end: Date)? {
        let base = day.startOfDay
        let from = base.addingHours(16)
        let until = base.addingDays(1).addingHours(12)
        let sleeps = AvailabilityOccurrences.between(blocks.filter(isNightSleep), from, until)
            .filter { $0.start < until && $0.end > base.addingDays(1) }
            .sorted { $0.start < $1.start }
        guard let first = sleeps.first else { return nil }
        var end = first.end
        for o in sleeps.dropFirst() where o.start <= end {
            end = max(end, o.end)
        }
        return (first.start, end)
    }

    /// A late night without 밤샘 mode: the study day's focus records end after midnight AND
    /// either at/after 02:00 or leave ≤ 6 hours until the planned wake-up.
    public static func detect(_ records: [FocusRecord], _ blocks: [UnavailableBlock], from: Date, to: Date) -> [NightRecord] {
        var groups: [Date: Date] = [:]
        for r in records where r.end > r.start {
            let day = StudyTime.studyDay(r.end.addingTimeInterval(-1))
            groups[day] = max(groups[day] ?? .distantPast, r.end)
        }
        var result: [NightRecord] = []
        for (day, end) in groups.sorted(by: { $0.key < $1.key }) {
            if day < from.startOfDay || day > to.startOfDay { continue }
            if end <= day.addingDays(1) { continue }
            let wake = nightOf(blocks, day)?.end
            let sleep = wake.flatMap { $0 > end ? $0.timeIntervalSince(end) / 3600 : nil }
            if end >= day.addingDays(1).addingHours(2) || (sleep ?? .infinity) <= autoSleepHours {
                result.append(NightRecord(day: day, bedtime: end, originalWake: wake, auto: true))
            }
        }
        return result
    }

    /// 밤샘 mode records plus detected nights (one per study day; the saved record wins).
    public static func merge(_ saved: [NightRecord], _ detected: [NightRecord]) -> [NightRecord] {
        let days = Set(saved.map { $0.day.startOfDay })
        return (saved + detected.filter { !days.contains($0.day.startOfDay) }).sorted { $0.day < $1.day }
    }

    private static func hours(_ h: Double) -> String {
        WorkloadPlan.duration(Int((h * 60).rounded()))
    }

    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// Morning (오늘 브리핑): about last night.
    public static func morning(_ nights: [NightRecord], _ today: Date) -> Care? {
        let yesterday = today.startOfDay.addingDays(-1)
        let last = between(nights, yesterday, yesterday).last
        let concern = check(nights, yesterday)
        let shortWeek = between(nights, today.startOfDay.addingDays(-7), yesterday).filter(isShort).count
        if let last, isShort(last) {
            return Care(level: concern.level == 2 || shortWeek >= 2 ? 2 : 1,
                        title: "어젯밤 \(clock(last.bedtime))까지 공부했어요",
                        body: "수면 \(hours(last.sleepHours ?? 0)). 오늘은 무리한 계획 대신 복습 위주로 가볍게 가요.",
                        detail: "💤 오늘은 23시 전에 마무리하면 내일 집중이 훨씬 좋아져요.")
        }
        if concern.level >= 1 {
            return Care(level: concern.level, title: "최근 7일 중 밤샘 \(concern.lastWeek)번",
                        body: concern.backToBack ? "이틀 연속 늦게 잤어요. 오늘은 일찍 자서 몸을 회복시켜요." : "밤샘이 잦아지고 있어요. 오늘은 계획을 조금 덜어도 괜찮아요.",
                        detail: nil)
        }
        return nil
    }

    /// Evening (오늘 공부 종료): the last 7 days, with next-day study when known.
    public static func evening(_ nights: [NightRecord], _ today: Date, _ recovery: Recovery?) -> Care? {
        let concern = check(nights, today)
        let shortCount = between(nights, today.startOfDay.addingDays(-6), today).filter(isShort).count
        if concern.level == 0 && shortCount == 0 { return nil }
        let level = concern.level == 2 || shortCount >= 2 ? 2 : 1
        var body: [String] = []
        if let average = concern.averageSleep { body.append("평균 수면 \(hours(average))") }
        if shortCount > 0 { body.append("5시간 이하 수면 \(shortCount)번") }
        if let r = recovery, r.drop >= 0.1 { body.append("밤샘 다음 날 공부한 시간이 평소보다 \(percent(r.drop)) 적었어요") }
        return Care(level: level, title: "최근 7일 중 밤샘 \(concern.lastWeek)번", body: body.joined(separator: " · "),
                    detail: level == 2 ? "⚠ 연속으로 늦게 자면 몸이 회복할 틈이 없어요. 이번 주는 밤샘 없이 마감까지 나눠 배치해 보는 건 어때요?"
                                       : "💤 오늘 밤은 평소 취침 시간에 자는 걸 권해요.")
    }

    /// Analytics period summary (성과 분석).
    public static func period(_ nights: [NightRecord], from: Date, to: Date, recovery: Recovery?, examEves: Int) -> Care? {
        let list = between(nights, from, to)
        let shortCount = list.filter(isShort).count
        if list.count < 2 && shortCount == 0 { return nil }
        var body = ["5시간 이하 수면 \(shortCount)회"]
        let sleeps = list.compactMap(\.sleepHours)
        if !sleeps.isEmpty { body.append("평균 수면 \(hours(sleeps.reduce(0, +) / Double(sleeps.count)))") }
        if examEves > 0 { body.append("시험 전날 밤샘 \(examEves)회") }
        let level = shortCount >= 3 || list.count >= 6 ? 2 : 1
        var detail: String? = nil
        if let r = recovery, r.drop >= 0.1 {
            detail = "밤샘 다음 날엔 공부한 시간이 평소보다 \(percent(r.drop)) 적었어요. 밤을 새운 만큼 다음 날이 줄어들어요."
        } else if level == 2 {
            detail = "⚠ 밤샘이 잦아요. 마감 전 며칠에 나눠 배치하면 밤을 덜 새워도 돼요."
        }
        var title = "이 기간 밤샘 \(list.count)회"
        if let bed = averageBedtime(list) {
            title += String(format: " · 평균 취침 %02d:%02d", bed / 60, bed % 60)
        }
        return Care(level: level, title: title, body: body.joined(separator: " · "), detail: detail)
    }

    /// Study minutes on the day after a late night vs other past days in the range.
    public static func nextDay(_ nights: [NightRecord], from: Date, to: Date, today: Date, minutes: (Date) -> Int) -> Recovery? {
        let a = from.startOfDay
        let b = to.startOfDay
        let now = today.startOfDay
        let after = Array(Set(between(nights, a.addingDays(-1), b).map { $0.day.startOfDay.addingDays(1) }
            .filter { $0 >= a && $0 <= b && $0 < now })).sorted()
        if after.isEmpty { return nil }
        var usual: [Int] = []
        var d = a
        while d <= b {
            if d < now && !after.contains(d) {
                let m = minutes(d)
                if m > 0 { usual.append(m) }
            }
            d = d.addingDays(1)
        }
        if usual.isEmpty { return nil }
        let afterAverage = Int((Double(after.map(minutes).reduce(0, +)) / Double(after.count)).rounded())
        let usualAverage = Int((Double(usual.reduce(0, +)) / Double(usual.count)).rounded())
        return Recovery(afterNight: afterAverage, usual: usualAverage,
                        drop: usualAverage > 0 ? max(0, 1 - Double(afterAverage) / Double(usualAverage)) : 0)
    }

    /// Late nights before an exam day (exam starts on the next study day).
    public static func examEves(_ nights: [NightRecord], _ tasks: [TaskItem], from: Date, to: Date) -> Int {
        let examDays = Set(tasks.compactMap { t -> Date? in
            guard t.effectiveKind == TaskKinds.exam, let s = t.startTime else { return nil }
            return StudyTime.studyDay(s)
        })
        return between(nights, from, to).filter { examDays.contains($0.day.startOfDay.addingDays(1)) }.count
    }

    /// Saved 밤샘 records plus nights detected from focus records in the range.
    public static func nights(_ prefs: Preferences, from: Date, to: Date) -> [NightRecord] {
        merge(prefs.allNighters, detect(prefs.focusRecords, prefs.effectiveBlocks, from: from, to: to))
    }
}

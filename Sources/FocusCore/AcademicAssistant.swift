import Foundation

/// Pure, deterministic scheduling helpers (지금 추천, AUTO 계획표 reverse planner,
/// estimate learning, patterns). Suggestions are read-only until confirmed.
public enum AcademicAssistant {
    public struct Next: Equatable {
        public var task: TaskItem
        public var step: TaskStep?
        public var remaining: Int
        public var available: Int
        public var reason: String
        public var score: Int

        public var title: String {
            step == nil ? task.title : task.title + " · " + (step?.title ?? "")
        }
    }

    /// Personal goal or official cutoff; plain study uses its goal or "never".
    public static func cutoff(_ task: TaskItem) -> Date {
        if task.effectiveKind == TaskKinds.study {
            return task.goalDeadline ?? Date.distantFuture
        }
        let official = WorkloadPlan.cutoff(task)
        if let goal = task.goalDeadline, goal < official { return goal }
        return official
    }

    static func protectedIntervals(_ blocks: [UnavailableBlock], _ from: Date, _ until: Date) -> [(Date, Date)] {
        AvailabilityOccurrences.between(blocks, from, until).map { ($0.start, $0.end) }
    }

    /// Free minutes left today between now (≥ 06:00) and 23:00.
    public static func freeToday(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date) -> Int {
        let a = maxDate(now, now.startOfDay.addingHours(6))
        let z = now.startOfDay.addingHours(23)
        if a >= z { return 0 }
        var occupied = protectedIntervals(blocks, a, z)
        occupied.append(contentsOf: ScheduleConflicts.slots(tasks).map { ($0.start, $0.end) })
        let length = z.timeIntervalSince(a) / 60
        return max(0, Int((length - FocusMetrics.unionMinutes(occupied, a, z)).rounded(.down)))
    }

    /// Fallback line when there is no recommendation (briefing §1.13).
    public static func noRecommendation(_ items: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date) -> String {
        let day = StudyTime.studyDay(now)
        let hour = DotNetDate.calendar.component(.hour, from: now)
        if hour < 6 { return "오늘 공부일이 곧 끝나요. 다음 공부일의 계획을 확인하세요." }
        if hour >= 23 { return "오늘 공부 가능 시간이 끝났어요. 남은 계획을 확인하세요." }
        let tasks = items
        if !StudyPlanRow.due(tasks, day).contains(where: { $0.task.countsAsStudy }) {
            return "오늘 남은 공부 계획이 없어요."
        }
        let current = protectedIntervals(blocks, now, now.startOfDay.addingDays(2)).filter { $0.0 <= now && now < $0.1 }
        if let block = current.max(by: { $0.1 < $1.1 }), block.1 > now {
            return "공부 불가 시간이에요. \(Fmt.monthDayTime.string(from: block.1)) 이후 계획을 확인하세요."
        }
        let studyIds = Set(tasks.filter(\.countsAsStudy).map(\.id))
        let next = ScheduleConflicts.slots(tasks)
            .filter { !$0.official && studyIds.contains($0.taskId) && $0.start > now && StudyTime.studyDay($0.start) == day }
            .enumerated().sorted { x, y in
                if x.element.start != y.element.start { return x.element.start < y.element.start }
                return x.offset < y.offset
            }.first?.element
        if let next {
            return "다음 공부: \(next.title) · \(Fmt.time.string(from: next.start)) 시작."
        }
        return "지금 시작할 수 있는 계획이 없어요. 남은 계획과 시간을 확인하세요."
    }

    /// 지금 추천 (one recommendation for right now).
    public static func recommend(_ items: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, examMode: Bool = false) -> Next? {
        let hour = DotNetDate.calendar.component(.hour, from: now)
        if hour < 6 || hour >= 23 { return nil }
        let tasks = items.filter { $0.countsAsStudy && !$0.isCompleted && !$0.archived }
        let slots = ScheduleConflicts.slots(items)
        let end = now.startOfDay.addingHours(23)
        let protectedSlots = protectedIntervals(blocks, now, end)
        if protectedSlots.contains(where: { $0.0 <= now && now < $0.1 }) { return nil }
        let current = slots.filter { $0.start <= now && now < $0.end }
        if current.contains(where: { $0.official }) || current.count > 1 { return nil }
        var stops = protectedSlots.map { $0.0 } + slots.map(\.start)
        stops = stops.filter { $0 > now }
        stops.append(end)
        let nextStop = stops.min() ?? end
        let available = max(0, Int((nextStop.timeIntervalSince(now) / 60).rounded(.down)))
        var candidates: [Next] = []
        for t in tasks {
            let due = cutoff(t)
            if due <= now { continue }
            if let prep = t.preparationDate, prep.startOfDay > now.startOfDay { continue }
            let steps = t.steps
            let list: [TaskStep?] = steps.isEmpty ? [nil] : steps.map { Optional($0) }
            for step in list {
                if (step?.effectiveProgress ?? t.overallProgress) >= 100 { continue }
                let remaining = step?.remainingMinutes ?? t.remainingEstimatedMinutes
                if remaining <= 0 { continue }
                let day = step?.plannedDate ?? WorkloadPlan.defaultDay(t)
                let slot = slots.first { $0.key == ScheduleConflicts.key(t.id, step?.id) }
                let running = slot.map { $0.start <= now && now < $0.end } ?? false
                if !current.isEmpty && !running { continue }
                if ScheduleConflicts.fixed(t, step) && !running { continue }
                if let s = slot, s.start > now { continue }
                if day.startOfDay > now.startOfDay && (t.effectiveKind == TaskKinds.study || slot != nil) { continue }
                var stop = nextStop
                if running, let s = slot, s.end < nextStop { stop = s.end }
                if due < stop { stop = due }
                let span = max(0, Int((stop.timeIntervalSince(now) / 60).rounded(.down)))
                let free = running ? span : min(available, span)
                if free < min(10, remaining) { continue }
                var reason = running ? "현재 배정된 공부 시간입니다." : "다음 일정 전 \(WorkloadPlan.duration(free))의 연속 여유가 있습니다."
                if remaining > free { reason += " 남은 분량 중 일부를 진행할 수 있습니다." }
                if t.effectiveKind != TaskKinds.study {
                    reason += " " + StudyTime.dday(due, now) + " · 마감이 가까운 공부 우선"
                }
                let days = due.timeIntervalSince(now) / 86400
                let urgency = days <= 1 ? 100 : days <= 3 ? 70 : days <= 7 ? 40 : days <= 14 ? 20 : 0
                var score = urgency
                if examMode && t.effectiveKind == TaskKinds.exam { score += 35 }
                score += TaskPriority.rank(t.priority) * 15
                if day.startOfDay < now.startOfDay {
                    score += 35
                } else if day.startOfDay == now.startOfDay {
                    score += 25
                }
                if remaining <= free { score += 5 }
                if day.startOfDay < now.startOfDay { reason += " 예정일이 지났습니다." }
                candidates.append(Next(task: t, step: step, remaining: remaining, available: free, reason: reason, score: score))
            }
        }
        let sorted = candidates.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.score != b.score { return a.score > b.score }
            let ca = cutoff(a.task)
            let cb = cutoff(b.task)
            if ca != cb { return ca < cb }
            if a.remaining != b.remaining { return a.remaining < b.remaining }
            if a.task.id != b.task.id { return a.task.id < b.task.id }
            return x.offset < y.offset
        }
        return sorted.first?.element
    }

    // MARK: Reverse planner (AUTO 계획표)

    public struct Part: Equatable {
        public var title: String
        public var minutes: Int
        public var stepId: String?

        public init(_ title: String, _ minutes: Int, stepId: String? = nil) {
            self.title = title
            self.minutes = minutes
            self.stepId = stepId
        }
    }

    public struct Placement: Equatable {
        public var part: Part
        public var start: Date
        public var end: Date
    }

    public struct ReverseResult: Equatable {
        public var slots: [Placement]
        public var missing: [String]
    }

    /// Plans parts backwards from the deadline (one per day first, then packed).
    public static func reverse(_ target: TaskItem, _ all: [TaskItem], _ blocks: [UnavailableBlock], _ parts: [Part], now: Date, dailyGoal: Int,
                               actual: @escaping (Date) -> Int, dayBefore: Bool, liveEnd: Date? = nil, rest: Bool = false, goalFor: ((Date) -> Int)? = nil) -> ReverseResult {
        var due = cutoff(target)
        if dayBefore { due = due.startOfDay }
        if due <= now || parts.isEmpty || parts.contains(where: { $0.minutes <= 0 || $0.minutes > 1020 }) {
            return ReverseResult(slots: [], missing: parts.map(\.title))
        }
        let tasks = all.filter { $0.id != target.id }
        let gap = rest ? 10 : 0
        var reservations: [(Date, Date)] = ScheduleConflicts.slots(tasks).map { ($0.start.addingMinutes(-gap), $0.end.addingMinutes(gap)) }
        if let live = liveEnd, live > now { reservations.append((now, live)) }
        var startDay = now.startOfDay
        if let prep = target.preparationDate, prep.startOfDay > startDay { startDay = prep.startOfDay }
        let limit = now.startOfDay.addingDays(90)
        let last = due.startOfDay < limit ? due.startOfDay : limit
        var work: [Date: Int] = [:]
        for e in WorkloadPlan.remaining(tasks) {
            work[e.date, default: 0] += e.minutes
        }
        func run(_ spread: Bool) -> ReverseResult {
            var chosen: [Placement] = []
            var reserved = reservations
            var missing: [String] = []
            var cursor = due
            for p in parts.reversed() {
                var found = false
                var d = last < cursor.startOfDay ? last : cursor.startOfDay
                while d >= startDay {
                    defer { d = d.addingDays(-1) }
                    var a = d.addingHours(6)
                    if a < now { a = now }
                    var z = d.addingHours(23)
                    if z > cursor { z = cursor }
                    if z <= a { continue }
                    let usedToday = chosen.filter { $0.start.startOfDay == d }.reduce(0) { $0 + $1.part.minutes }
                    let used = max(0, actual(d)) + (work[d] ?? 0) + usedToday
                    if used + p.minutes > (goalFor?(d) ?? dailyGoal) { continue }
                    let blockers = reserved + protectedIntervals(blocks, a, z)
                    guard let at = lastFit(a, z, p.minutes, blockers) else { continue }
                    let finish = at.addingMinutes(p.minutes)
                    chosen.append(Placement(part: p, start: at, end: finish))
                    reserved.append((at.addingMinutes(-gap), finish.addingMinutes(gap)))
                    cursor = spread ? d : at.addingMinutes(-gap)
                    found = true
                    break
                }
                if !found {
                    missing.append(p.title)
                    break
                }
            }
            if !missing.isEmpty {
                return ReverseResult(slots: [], missing: parts.prefix(parts.count - chosen.count).map(\.title))
            }
            return ReverseResult(slots: chosen.reversed(), missing: [])
        }
        let first = run(true)
        return first.missing.isEmpty ? first : run(false)
    }

    /// Latest minute-aligned start for `minutes` inside [from, until) avoiding reservations.
    public static func lastFit(_ from: Date, _ until: Date, _ minutes: Int, _ reserved: [(Date, Date)]) -> Date? {
        if until <= from || minutes <= 0 { return nil }
        func floorMinute(_ t: Date) -> Date {
            Date(timeIntervalSince1970: (t.timeIntervalSince1970 / 60).rounded(.down) * 60)
        }
        var cursor = floorMinute(until)
        let duration = Double(minutes) * 60
        let blocks = reserved.filter { $0.1 > $0.0 && $0.1 > from && $0.0 < until }.enumerated().sorted { x, y in
            if x.element.1 != y.element.1 { return x.element.1 > y.element.1 }
            return x.offset < y.offset
        }.map { $0.element }
        for block in blocks {
            if block.0 >= cursor { continue }
            let candidate = cursor.addingTimeInterval(-duration)
            if candidate >= block.1 && candidate >= from { return candidate }
            if block.0 < cursor && block.1 > candidate { cursor = floorMinute(block.0) }
        }
        let candidate = cursor.addingTimeInterval(-duration)
        return candidate >= from ? candidate : nil
    }

    // MARK: Estimate learning and patterns

    public struct Estimate: Equatable {
        public var subject: String
        public var kind: String
        public var records: Int
        public var expected: Int
        public var actual: Int

        public var ratio: Double { Double(actual) / Double(expected) }

        public func suggest(_ minutes: Int) -> Int {
            let r = clampD(ratio, 0.5, 2)
            return clamp(roundAway(Double(minutes) * r), 1, 100000)
        }
    }

    /// Measured duration ratios by (subject, kind) over the last 90 days (≥ 3 records, ≥ 60 min).
    public static func learn(_ history: [TaskItem], _ today: Date) -> [Estimate] {
        let first = today.startOfDay.addingDays(-90)
        let last = today.startOfDay
        var order: [String] = []
        var groups: [String: (subject: String, kind: String, goals: [DailyStudyGoal])] = [:]
        for t in history where t.countsAsStudy {
            for g in t.dailyGoals {
                let d = g.day.startOfDay
                if d < first || d > last { continue }
                let subject = g.creditSubject ?? t.subject
                if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let key = subject + "\u{1}" + t.effectiveKind
                if groups[key] == nil {
                    order.append(key)
                    groups[key] = (subject, t.effectiveKind, [])
                }
                groups[key]?.goals.append(g)
            }
        }
        var result: [Estimate] = []
        for key in order {
            guard let group = groups[key] else { continue }
            var records = 0
            var expected = 0
            var actual = 0
            for g in group.goals {
                let c = StudyAnalytics.compare([g])
                if c.comparableExpected > 0 && c.comparableActual > 0 {
                    records += 1
                    expected += c.comparableExpected
                    actual += c.comparableActual
                }
            }
            if records >= 3 && expected >= 60 {
                result.append(Estimate(subject: group.subject, kind: group.kind, records: records, expected: expected, actual: actual))
            }
        }
        return result.sorted { a, b in
            if a.subject != b.subject { return a.subject < b.subject }
            return a.kind < b.kind
        }
    }

    public struct Weekday: Equatable {
        /// 0 = Sunday … 6 = Saturday.
        public var day: Int
        public var done: Int
        public var total: Int
    }

    /// Closed planned goals of the last 30 days by weekday (Monday first).
    public static func patterns(_ history: [TaskItem], _ today: Date) -> [Weekday] {
        let first = today.startOfDay.addingDays(-29)
        let last = today.startOfDay
        var done = [Int](repeating: 0, count: 7)
        var total = [Int](repeating: 0, count: 7)
        for t in history where t.countsAsStudy {
            for g in t.dailyGoals where !g.creditOnly && g.closed {
                let d = g.day.startOfDay
                if d < first || d > last { continue }
                let w = d.dotNetWeekday
                total[w] += 1
                if g.current >= 100 { done[w] += 1 }
            }
        }
        return [1, 2, 3, 4, 5, 6, 0].filter { total[$0] > 0 }.map { Weekday(day: $0, done: done[$0], total: total[$0]) }
    }

    public struct TimeBand: Equatable {
        public var label: String
        public var done: Int
        public var total: Int
    }

    /// Completion by planned start time band (uses the observed slot snapshot).
    public static func timePatterns(_ history: [TaskItem], _ today: Date) -> [TimeBand] {
        func band(_ hour: Int) -> String {
            hour < 6 ? "00–06시" : hour < 12 ? "06–12시" : hour < 18 ? "12–18시" : "18–24시"
        }
        let first = today.startOfDay.addingDays(-29)
        let last = today.startOfDay
        var done: [String: Int] = [:]
        var total: [String: Int] = [:]
        for t in history where t.countsAsStudy {
            for g in t.dailyGoals where !g.creditOnly && g.closed {
                guard let start = g.plannedStartAt else { continue }
                let d = g.day.startOfDay
                if d < first || d > last { continue }
                let label = band(DotNetDate.calendar.component(.hour, from: start))
                total[label, default: 0] += 1
                if g.current >= 100 { done[label, default: 0] += 1 }
            }
        }
        return total.keys.sorted().map { TimeBand(label: $0, done: done[$0] ?? 0, total: total[$0] ?? 0) }
    }

    /// Median credited minutes of active days in the last 30 days (needs ≥ 5 days).
    public static func typicalDay(_ history: [TaskItem], _ today: Date) -> Int? {
        let first = today.startOfDay.addingDays(-29)
        let last = today.startOfDay
        var totals: [Date: Int] = [:]
        for t in history where t.countsAsStudy {
            for g in t.dailyGoals {
                let d = g.day.startOfDay
                if d < first || d > last { continue }
                totals[d, default: 0] += g.creditMinutes
            }
        }
        let values = totals.values.filter { $0 > 0 }.sorted()
        return values.count < 5 ? nil : values[values.count / 2]
    }
}

// MARK: - StudyAnalytics

public enum StudyAnalytics {
    public struct DurationComparison: Equatable {
        public var estimated: Int
        public var comparableExpected: Int
        public var comparableActual: Int
        public var enteredSegments: Int

        public var difference: Int { comparableActual - comparableExpected }
        public var ratio: Double? { comparableExpected > 0 ? Double(comparableActual) / Double(comparableExpected) : nil }
    }

    public static func expected(_ goal: DailyStudyGoal) -> Int {
        StudyJournal.creditDelta(goal.creditEstimate ?? goal.estimatedMinutes, goal.creditBaseline ?? goal.baseline, goal.creditCurrent ?? goal.current)
    }

    public static func compare(_ goals: [DailyStudyGoal]) -> DurationComparison {
        var estimated = 0
        var expectedTotal = 0
        var actual = 0
        var segments = 0
        for g in goals {
            estimated += expected(g)
            guard let list = g.actualSegments, StudyDuration.valid(g) else { continue }
            for s in list {
                let e = StudyJournal.creditDelta(g.creditEstimate ?? g.estimatedMinutes, s.from, s.to)
                if e <= 0 { continue }
                expectedTotal += e
                actual += s.minutes
                segments += 1
            }
        }
        return DurationComparison(estimated: estimated, comparableExpected: expectedTotal, comparableActual: actual, enteredSegments: segments)
    }

    public struct Period: Equatable {
        public var minutes: Int
        public var previousMinutes: Int
        public var days: Int
        public var activeDays: Int
        public var completed: Int
        public var planned: Int
        public var moved: Int
        public var efficiency: DurationComparison
        public var closedAverage: Double?
        public var closedDays: Int
        public var goalMinutes: Int
        public var goalStudyMinutes: Int
        public var goalDays: Int
    }

    /// 성과 분석 period summary ending on `end` (inclusive) of `days` days.
    public static func summarize(_ tasks: [TaskItem], _ results: [FocusDayResult], end: Date, days: Int, today: Date, todayGoal: Int) -> Period {
        let list = tasks.filter(\.countsAsStudy)
        let last = end.startOfDay
        let first = last.addingDays(1 - days)
        var goals: [DailyStudyGoal] = []
        var previous = 0
        let previousStart = first.addingDays(-days)
        for t in list {
            for g in t.dailyGoals {
                let d = g.day.startOfDay
                if d >= first && d <= last { goals.append(g) }
                if d < first && d >= previousStart { previous += g.creditMinutes }
            }
        }
        let planned = goals.filter { !$0.creditOnly }
        // Latest final (v3) result per day with data.
        var finalsByDay: [Date: FocusDayResult] = [:]
        for r in results {
            let d = r.day.startOfDay
            if d < first || d > last || r.scoreVersion < 3 || !(r.total > 0 || r.actual > 0) { continue }
            if let existing = finalsByDay[d] {
                let a = existing.closedAt ?? .distantPast
                let b = r.closedAt ?? .distantPast
                if b > a { finalsByDay[d] = r }
            } else {
                finalsByDay[d] = r
            }
        }
        let finals = Array(finalsByDay.values)
        var goalMinutes = finals.filter { $0.goal > 0 }.reduce(0) { $0 + $1.goal }
        var goalActual = finals.filter { $0.goal > 0 }.reduce(0) { $0 + $1.actual }
        var goalDays = finals.filter { $0.goal > 0 }.count
        let todayDate = today.startOfDay
        if todayDate >= first && todayDate <= last && finalsByDay[todayDate] == nil && !results.contains(where: { $0.day.startOfDay == todayDate }) {
            goalMinutes += todayGoal
            goalActual += goals.filter { $0.day.startOfDay == todayDate }.reduce(0) { $0 + $1.creditMinutes }
            goalDays += 1
        }
        var moved = 0
        for t in list {
            for e in t.postponements where PostponementLog.isManual(e) {
                let d = PostponementLog.eventDay(e)
                if d >= first && d <= last { moved += 1 }
            }
        }
        let activeDays = Set(goals.filter { $0.creditMinutes > 0 }.map { $0.day.startOfDay }).count
        let average: Double? = finals.isEmpty ? nil : Double(finals.reduce(0) { $0 + $1.score }) / Double(finals.count)
        return Period(minutes: goals.reduce(0) { $0 + $1.creditMinutes }, previousMinutes: previous, days: days, activeDays: activeDays,
                      completed: planned.filter { $0.current >= 100 }.count, planned: planned.count, moved: moved,
                      efficiency: compare(goals), closedAverage: average, closedDays: finals.count,
                      goalMinutes: goalMinutes, goalStudyMinutes: goalActual, goalDays: goalDays)
    }
}

// MARK: - SubjectStudyTotals

public enum SubjectStudyTotals {
    /// Credited minutes per subject ("미분류" for none) in [from, to] (study days).
    public static func aggregate(_ tasks: [TaskItem], from: Date, to: Date, term: AcademicPeriod? = nil) -> [String: Int] {
        let a = from.startOfDay
        let z = to.startOfDay
        var result: [String: Int] = [:]
        var keys: [String: String] = [:]
        for t in tasks where t.countsAsStudy {
            if let term, let termId = t.termId, termId != term.id { continue }
            for g in t.dailyGoals {
                let d = g.day.startOfDay
                if d < a || d > z { continue }
                let credit = g.creditSubject ?? ""
                var subject = credit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? t.subject : credit
                if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { subject = "미분류" }
                let lower = subject.lowercased()
                let key = keys[lower] ?? subject
                keys[lower] = key
                result[key, default: 0] += g.creditMinutes
            }
        }
        return result
    }
}

// MARK: - Life classification

public enum LifeNameRules {
    public static func suggest(_ title: String) -> Bool? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.count < 2 { return nil }
        if ["공부", "복습", "예습", "문제풀이", "시험공부", "강의"].contains(where: { clean.contains($0) }) { return false }
        if ["우체국", "쓰레기", "은행", "장보기", "청소", "세탁", "병원", "택배"].contains(where: { clean.contains($0) }) { return true }
        return nil
    }
}

public enum LifeClassification {
    /// Previous explicit choice for the exact title wins; otherwise name rules.
    public static func suggest(_ history: [TaskItem], _ title: String) -> Bool? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.count < 2 { return nil }
        let matches = history.filter { $0.effectiveKind == TaskKinds.study && $0.title.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(clean) == .orderedSame }
        func stamp(_ t: TaskItem) -> Date {
            t.classificationUpdatedAt ?? t.createdAt ?? t.completedAt ?? t.startTime ?? .distantPast
        }
        var best: TaskItem?
        for t in matches {
            if let b = best {
                if stamp(t) > stamp(b) { best = t }
            } else {
                best = t
            }
        }
        if let previous = best { return previous.isLife }
        return LifeNameRules.suggest(clean)
    }
}

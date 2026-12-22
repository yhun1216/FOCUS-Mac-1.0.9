import Foundation

// MARK: - ScheduleCalendarData (월간 달력 / 브리핑 공통)

public enum ScheduleCalendarData {
    public struct Entry: Equatable {
        public var day: Date
        public var label: String
        public var title: String
        /// Theme ink key (TaskKinds.color or "Muted").
        public var color: String
        public var details: String
        public var task: TaskItem
        public var step: TaskStep?
        public var isPlan: Bool
        public var done: Bool
        /// 0 official deadline, 1 personal goal, 2 plan, 3 close record.
        public var order: Int
    }

    /// Calendar (midnight) entries, or 06:00 study-day entries when `studyDays`.
    public static func entries(_ tasks: [TaskItem], studyDays: Bool = false) -> [Entry] {
        var result: [Entry] = []
        func allocate(_ day: Date, _ s: Int?, _ e: Int?, _ est: Int, _ rem: Int) -> [StudySlice] {
            studyDays ? StudyTime.allocate(day, s, e, est, rem) : StudyTime.allocateCalendar(day, s, e, est, rem)
        }
        func dayOf(_ d: Date) -> Date {
            studyDays ? StudyTime.studyDay(d) : d.startOfDay
        }
        for t in ScheduleArchive.calendarTasks(tasks) {
            let kind = t.effectiveKind
            let cutoff = WorkloadPlan.cutoff(t)
            let color = TaskKinds.color(t.displayKind)
            if kind != TaskKinds.study {
                let label = TaskKinds.deadlineLabel(kind)
                var details = Fmt.time.string(from: cutoff) + " · " + TaskPriority.display(t.priority) + " 중요도"
                if !t.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    details += " · " + t.subject
                }
                result.append(Entry(day: dayOf(cutoff), label: label, title: t.title, color: color, details: details, task: t, step: nil, isPlan: false, done: t.isCompleted, order: 0))
                if let goal = t.goalDeadline, goal < cutoff {
                    result.append(Entry(day: dayOf(goal), label: "개인 목표", title: t.title, color: color,
                                        details: Fmt.time.string(from: goal) + " · 공식 " + Fmt.monthDayTime.string(from: cutoff),
                                        task: t, step: nil, isPlan: false, done: t.isCompleted || t.overallProgress == 100, order: 1))
                }
            }
            let steps = t.steps
            let planLabel = t.countsAsStudy ? "공부" : "생활"
            if !steps.isEmpty {
                for step in steps {
                    let day = (step.plannedDate ?? WorkloadPlan.defaultDay(t)).startOfDay
                    let done = t.isCompleted || step.effectiveProgress == 100
                    for slice in allocate(day, step.plannedStart, step.plannedEnd, step.effectiveEstimatedMinutes, done ? 0 : step.remainingMinutes) {
                        var details = ""
                        if let a = slice.startAt, let b = slice.endAt {
                            details = Fmt.monthDayTime.string(from: a) + "–" + Fmt.monthDayTime.string(from: b) + " · "
                        }
                        details += "진행 \(t.isCompleted ? 100 : step.effectiveProgress)% · 해당일 남은 \(WorkloadPlan.duration(slice.minutes))"
                        result.append(Entry(day: slice.day, label: planLabel, title: t.title + " · " + step.title, color: color, details: details, task: t, step: step, isPlan: true, done: done, order: 2))
                    }
                }
            } else if kind == TaskKinds.study || t.plannedDate != nil || t.estimatedMinutes > 0 {
                let day = WorkloadPlan.defaultDay(t)
                let done = t.isCompleted || t.overallProgress == 100
                let slot = StudyTime.times(t, nil)
                for slice in allocate(day, slot.0, slot.1, StudyTime.effectiveEstimate(t), done ? 0 : t.remainingEstimatedMinutes) {
                    var details = ""
                    if let a = slice.startAt, let b = slice.endAt {
                        details = Fmt.monthDayTime.string(from: a) + "–" + Fmt.monthDayTime.string(from: b) + " · "
                    }
                    details += "진행 \(t.overallProgress)% · 해당일 남은 \(WorkloadPlan.duration(slice.minutes))"
                    result.append(Entry(day: slice.day, label: planLabel, title: t.title, color: color, details: details, task: t, step: nil, isPlan: true, done: done, order: 2))
                }
            }
            for goal in t.dailyGoals where goal.closed && goal.moved {
                let moved = goal.movedTo.map { Fmt.md.string(from: $0) + "로 이동" } ?? "이동"
                result.append(Entry(day: goal.day.startOfDay, label: "마감 기록", title: goal.title, color: "Muted",
                                    details: "\(goal.current)% · 남은 공부 \(moved)", task: t, step: nil, isPlan: false, done: true, order: 3))
            }
        }
        return result
    }
}

// MARK: - BriefingData (오늘 브리핑 / 3일 브리핑)

/// Read-only study-day projection (06:00); civil calendar dates remain unchanged.
public enum BriefingData {
    public struct Row: Equatable {
        public var task: TaskItem
        public var step: TaskStep?
        public var day: Date
        public var title: String
        public var caption: String
        public var time: String
        public var done: Bool
        public var moved: Bool
        public var order: Int
    }

    public struct Day: Equatable {
        public var date: Date
        public var rows: [Row]
        public var load: Int
        public var capacity: Int
        public var unknown: Int

        public var done: Int { rows.filter(\.done).count }
    }

    public struct Snapshot: Equatable {
        public var today: Day
        public var ahead: [Day]
        public var deadlines: [TaskItem]
        public var planned: Int
        public var credited: Int
        public var studyDay: Date
        public var advice: String
    }

    public static func create(_ history: [TaskItem], _ unavailable: [UnavailableBlock], now: Date, goal: Int, goalFor: ((Date) -> Int)? = nil) -> Snapshot {
        let all = history
        let visible = ScheduleArchive.calendarTasks(all)
        let active = visible.filter { !$0.archived && !$0.isCompleted }
        let blocks = unavailable
        let first = StudyTime.studyDay(now)
        let last = first.addingDays(3)
        var rows: [Row] = []
        for e in ScheduleCalendarData.entries(visible, studyDays: true) where e.day >= first && e.day <= last && e.order != 3 {
            let slot = StudyTime.times(e.task, e.step)
            var time: String
            if e.isPlan {
                time = StudyTime.range(slot.0, slot.1)
            } else {
                let at = e.order == 1 ? (e.task.goalDeadline ?? WorkloadPlan.cutoff(e.task)) : WorkloadPlan.cutoff(e.task)
                time = Fmt.time.string(from: at)
            }
            if time.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { time = "시간 미정" }
            let caption: String
            if e.isPlan {
                caption = TaskKinds.display(e.task.displayKind) + (e.task.countsAsStudy && e.task.effectiveKind != TaskKinds.study ? " · 공부" : "")
            } else {
                caption = e.task.effectiveKind + " · " + e.label
            }
            rows.append(Row(task: e.task, step: e.step, day: e.day, title: e.title, caption: caption, time: time, done: e.done, moved: false, order: e.order))
        }
        // Today's original plan remains visible after postponing or closing it.
        var present = Set(rows.filter { $0.day == first && $0.order == 2 }.map { $0.task.id + "\u{1}" + ($0.step?.id ?? "\u{0}") })
        for t in visible {
            let events = t.postponements.filter { ($0.studyFromDay ?? $0.from.startOfDay) == first && $0.to.startOfDay > first }
            let ordered = events.enumerated().sorted { x, y in
                if x.element.recordedAt != y.element.recordedAt { return x.element.recordedAt > y.element.recordedAt }
                return x.offset < y.offset
            }.map { $0.element }
            for e in ordered {
                let key = t.id + "\u{1}" + (e.stepId ?? "\u{0}")
                if present.contains(key) { continue }
                present.insert(key)
                rows.append(Row(task: t, step: t.step(e.stepId), day: first, title: e.title, caption: TaskKinds.display(t.displayKind) + " · 미완료",
                                time: Fmt.md.string(from: e.to) + " 이동 · \(e.percent)%", done: false, moved: true, order: 3))
            }
        }
        for row in StudyPlanRow.steps(visible, first, studyDay: true) {
            guard let g = row.closedGoal, g.moved else { continue }
            let key = row.task.id + "\u{1}" + (g.stepId ?? "\u{0}")
            if present.contains(key) { continue }
            present.insert(key)
            let move = g.movedTo.map { Fmt.md.string(from: $0) + " 이동" } ?? "이동"
            rows.append(Row(task: row.task, step: row.step, day: first, title: row.title, caption: TaskKinds.display(row.task.displayKind) + " · 미완료",
                            time: "\(move) · \(g.current)%", done: false, moved: true, order: 3))
        }
        var loads: [Date: Int] = [:]
        for e in WorkloadPlan.remaining(active) where e.date >= first && e.date <= last {
            loads[e.date.startOfDay, default: 0] += e.minutes
        }
        let official = ScheduleConflicts.slots(active).filter { $0.official || $0.kind == TaskKinds.life }
        func one(_ date: Date) -> Day {
            let entries = rows.filter { $0.day == date }.enumerated().sorted { x, y in
                let a = x.element
                let b = y.element
                if a.done != b.done { return !a.done }
                if a.order != b.order { return a.order < b.order }
                if a.time != b.time { return a.time < b.time }
                let c = a.title.localizedCompare(b.title)
                if c != .orderedSame { return c == .orderedAscending }
                return x.offset < y.offset
            }.map { $0.element }
            let start = date.addingHours(6)
            let end = date.addingHours(23)
            var reservations: [(Date, Date)] = StudyAvailability.slices(blocks, date).map { (date.addingMinutes($0.start), date.addingMinutes($0.end)) }
            reservations.append(contentsOf: official.map { ($0.start, $0.end) })
            let free = (end.timeIntervalSince(start) / 60 - FocusMetrics.unionMinutes(reservations, start, end)).rounded(.down)
            let capacity = Int(max(0, min(Double(clamp(goalFor?(date) ?? goal, 1, 1440)), free)))
            let unknown = entries.filter { $0.order == 2 && !$0.done && StudyTime.effectiveEstimate($0.task, $0.step) <= 0 }.count
            return Day(date: date, rows: entries, load: loads[date] ?? 0, capacity: capacity, unknown: unknown)
        }
        let today = one(first)
        let ahead = (1...3).map { one(first.addingDays($0)) }
        let studyDay = StudyTime.studyDay(now)
        var plannedDouble = 0.0
        for t in all where t.countsAsStudy {
            for g in t.dailyGoals where g.day.startOfDay == studyDay && !g.creditOnly {
                plannedDouble += g.planned
            }
        }
        var planned = roundAway(plannedDouble)
        for t in visible where t.countsAsStudy {
            let goals = t.dailyGoals.filter { $0.day.startOfDay == studyDay && !$0.creditOnly }
            let steps = t.steps
            let list: [TaskStep?] = steps.isEmpty ? [nil] : steps.map { Optional($0) }
            let allGoals = t.dailyGoals
            for step in list {
                if goals.contains(where: { $0.stepId == step?.id }) { continue }
                if let completed = t.completedAt, t.isCompleted, completed < StudyTime.dayStart(studyDay) { continue }
                let prior = allGoals.filter { $0.stepId == step?.id && $0.day.startOfDay < studyDay }.map { $0.creditCurrent ?? $0.current }.max() ?? 0
                if prior >= 100 { continue }
                let estimate = StudyTime.effectiveEstimate(t, step)
                if estimate <= 0 { continue }
                let slot = StudyTime.times(t, step)
                let day = step?.plannedDate ?? WorkloadPlan.defaultDay(t)
                for slice in StudyTime.allocate(day, slot.0, slot.1, estimate, TaskItem.remaining(estimate, prior)) where slice.day == studyDay {
                    planned += slice.minutes
                }
            }
        }
        let horizon = now.startOfDay.addingDays(5)
        let deadlines = active.filter { t in
            t.effectiveKind != TaskKinds.study && WorkloadPlan.cutoff(t) >= now && WorkloadPlan.cutoff(t).startOfDay <= horizon
        }.enumerated().sorted { x, y in
            let ca = WorkloadPlan.cutoff(x.element)
            let cb = WorkloadPlan.cutoff(y.element)
            if ca != cb { return ca < cb }
            let ra = TaskPriority.rank(x.element.priority)
            let rb = TaskPriority.rank(y.element.priority)
            if ra != rb { return ra > rb }
            return x.offset < y.offset
        }.map { $0.element }
        return Snapshot(today: today, ahead: ahead, deadlines: deadlines, planned: planned, credited: StudyJournal.credited(all, studyDay), studyDay: studyDay, advice: advice(ahead))
    }

    /// Theme key for a day's load.
    public static func loadColor(_ day: Day) -> String {
        if day.load > day.capacity { return "UrgencyRed" }
        if day.load > 0 && Double(day.load) >= Double(day.capacity) * 0.8 { return "UrgencyOrange" }
        return "UrgencyGreen"
    }

    public static func advice(_ ahead: [Day]) -> String {
        if ahead.isEmpty { return "예정 일정이 없어요." }
        var heavy: Day?
        for d in ahead where d.load > d.capacity {
            if let h = heavy {
                if d.load - d.capacity > h.load - h.capacity { heavy = d }
            } else {
                heavy = d
            }
        }
        var light = ahead[0]
        for d in ahead.dropFirst() where d.capacity - d.load > light.capacity - light.load {
            light = d
        }
        if let heavy {
            var result = "\(Fmt.md.string(from: heavy.date))의 예상 공부가 목표·가용시간보다 \(WorkloadPlan.duration(heavy.load - heavy.capacity)) 많아요."
            if light.date != heavy.date && light.capacity > light.load {
                result += " \(Fmt.md.string(from: light.date)) 등 여유 있는 날에 주간 시간표에서 계획을 옮겨 보세요."
            } else {
                result += " 계획의 우선순위와 예상시간을 다시 확인하세요."
            }
            return result
        }
        if ahead.contains(where: { $0.unknown > 0 }) {
            return "예상시간이 없는 계획이 있어요. 시간을 입력하면 3일 부하를 더 정확하게 볼 수 있습니다."
        }
        if ahead.contains(where: { $0.load > 0 && Double($0.load) >= Double($0.capacity) * 0.8 }) {
            return "공부가 몰린 날이 있어요. 미리 일부를 끝내거나 일정을 재조정해 여유를 남기세요."
        }
        return "앞으로 3일의 입력된 계획량은 여유 있는 편이에요. 마감이 가까운 계획부터 준비하세요."
    }
}

// MARK: - FocusRecordGroups (집중 세션 기록)

/// Timer + manually entered clock intervals only; never credited completion minutes.
public enum FocusRecordGroups {
    public enum Period: Equatable {
        case today
        case week
        case all
    }

    public struct Group: Equatable {
        public var subject: String
        public var records: [FocusRecord]
        public var minutes: Int
    }

    public struct Slice: Equatable {
        public var record: FocusRecord
        public var day: Date
        public var start: Date
        public var end: Date
    }

    public static func bounds(_ records: [FocusRecord], _ now: Date, _ period: Period) -> (start: Date, end: Date) {
        let day = StudyTime.studyDay(now)
        let start: Date
        switch period {
        case .today:
            start = StudyTime.dayStart(day)
        case .week:
            start = StudyTime.dayStart(PostponementLog.weekStart(day))
        case .all:
            start = records.map(\.start).min() ?? now
        }
        return (start, now)
    }

    /// Display subject; empty → "미분류".
    public static func name(_ r: FocusRecord) -> String {
        let s = r.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "미분류" : s
    }

    public static func summaries(_ records: [FocusRecord], _ start: Date, _ end: Date) -> [Group] {
        var order: [String] = []
        var groups: [String: [FocusRecord]] = [:]
        for r in records where r.end > start && r.start < end && r.end > r.start {
            let n = name(r)
            let key = order.first { $0.caseInsensitiveCompare(n) == .orderedSame } ?? n
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(r)
        }
        var result: [Group] = []
        for key in order {
            let list = (groups[key] ?? []).sorted { $0.start > $1.start }
            let minutes = Int(FocusMetrics.unionMinutes(list.map { ($0.start, $0.end) }, start, end).rounded(.down))
            result.append(Group(subject: key, records: list, minutes: minutes))
        }
        return result.sorted { $0.subject.localizedCaseInsensitiveCompare($1.subject) == .orderedAscending }
    }

    /// Records split at 06:00 study-day boundaries.
    public static func slices(_ records: [FocusRecord], _ from: Date, _ until: Date) -> [Slice] {
        var result: [Slice] = []
        for r in records {
            var a = r.start > from ? r.start : from
            let b = r.end < until ? r.end : until
            while a < b {
                let day = StudyTime.studyDay(a)
                let edge = StudyTime.dayStart(day.addingDays(1))
                let end = edge < b ? edge : b
                result.append(Slice(record: r, day: day, start: a, end: end))
                a = end
            }
        }
        return result
    }
}

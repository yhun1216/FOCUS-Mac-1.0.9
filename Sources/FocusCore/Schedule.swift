import Foundation

// Legacy helpers of the first Mac build. They are kept so the phase-1 views keep
// compiling; new UI should use ScheduleScope, StudyPlanRow, ScheduleCalendarData,
// BriefingData and TaskItem.displayState (faithful Windows ports) instead.

// MARK: - Countdown / battery (TaskItem.Refresh)

public enum UrgencyTone: Equatable {
    case blue, green, yellow, orange, red, done
}

public struct Countdown: Equatable {
    public var dayText: String
    public var phase: String
    public var remainingText: String
    public var level: Double
    public var tone: UrgencyTone
    public var overdue: Bool
}

public enum Display {
    public static func format(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let days = s / 86400
        let hours = (s % 86400) / 3600
        let minutes = (s % 3600) / 60
        if days >= 1 { return "\(days)일 " + String(format: "%02d시간", hours) }
        if s >= 3600 { return "\(s / 3600)시간 " + String(format: "%02d분", minutes) }
        return String(format: "%02d분 %02d초", minutes, s % 60)
    }

    public static func urgency(days: Double) -> UrgencyTone {
        days <= 2 ? .red : days <= 7 ? .orange : days <= 15 ? .green : .blue
    }

    public static func countdown(_ task: TaskItem, now: Date, startWaitMinutes: Int = 180) -> Countdown {
        let kind = task.effectiveKind
        let target = task.target(now)
        let waiting = !TaskKinds.deadlineOnly(kind) && task.startTime == target && now < target
        let label = TaskKinds.deadlineLabel(kind)
        var phase: String
        if TaskKinds.deadlineOnly(kind) {
            if let g = task.goalDeadline, target == g {
                phase = "목표까지"
            } else if let g = task.goalDeadline, g <= now, now < task.deadline {
                phase = "목표 지남 · \(label)까지"
            } else {
                phase = "\(label)까지"
            }
        } else if waiting {
            phase = kind == TaskKinds.exam ? "시험 시작까지" : "시작까지"
        } else {
            phase = "종료까지"
        }
        let remaining = target.timeIntervalSince(now)
        let overdue = task.isOverdue(now)
        let denominator: Double
        if kind != TaskKinds.study {
            denominator = 30 * 86400
        } else if waiting {
            denominator = Double(startWaitMinutes) * 60
        } else {
            denominator = max(1, task.deadline.timeIntervalSince(task.startTime ?? task.deadline))
        }
        let level = task.isCompleted || overdue ? 0 : min(1, max(0, remaining / denominator))
        var tone: UrgencyTone
        if task.isCompleted {
            tone = .done
        } else if kind == TaskKinds.study && waiting {
            tone = level > 0.5 ? .green : level > 0.2 ? .yellow : .red
        } else {
            tone = urgency(days: remaining / 86400)
        }
        var text = task.isCompleted ? "완료" : overdue ? format(now.timeIntervalSince(task.deadline)) + " 지남" : format(remaining)
        if task.isCompleted {
            phase = "완료"
        } else if overdue {
            phase = "기한 초과"
            text = format(now.timeIntervalSince(task.deadline)) + " 지남"
        }
        let days = now.daysUntil(target)
        let dayText = task.isCompleted ? "완료" : overdue ? "기한 초과" : days == 0 ? "D-Day" : "D-\(days)"
        return Countdown(dayText: dayText, phase: phase, remainingText: text, level: level, tone: tone, overdue: overdue)
    }

    /// Remaining-time battery (v1.2.5.2): >7d green, 2–7d orange, ≤2d red; empties from the left over 30 days.
    public static func timeBattery(_ task: TaskItem, now: Date) -> (level: Double, tone: UrgencyTone) {
        if task.isCompleted { return (0, .done) }
        let days = task.deadline.timeIntervalSince(now) / 86400
        let tone: UrgencyTone = days > 7 ? .green : days > 2 ? .orange : .red
        return (min(1, max(0, days / 30)), tone)
    }

    /// Study progress battery: 0–1/3 red, to 2/3 orange, above green; fills from the left.
    public static func progressBattery(_ percent: Int) -> (level: Double, tone: UrgencyTone) {
        let p = Double(min(100, max(0, percent))) / 100
        let tone: UrgencyTone = p > 2.0 / 3 ? .green : p > 1.0 / 3 ? .orange : .red
        return (p, tone)
    }
}

// MARK: - Plan rows (task or one of its steps)

public struct PlanRow: Identifiable, Equatable {
    public var task: TaskItem
    public var step: TaskStep?
    public var day: Date

    public var id: String { task.id + "/" + (step?.id ?? "-") + "/" + Fmt.dayKey.string(from: day) }

    public var title: String {
        if let step { return step.title.isEmpty ? task.title : "\(task.title) · \(step.title)" }
        return task.title
    }

    public var isDone: Bool {
        if let step { return step.done || step.effectiveProgress == 100 }
        return task.isCompleted
    }

    public var times: (Int?, Int?) { StudyTime.times(task, step) }

    public var timeText: String {
        let (s, e) = times
        return s != nil && e != nil ? StudyTime.range(s, e) : "시간 미정"
    }

    public var startAt: Date? {
        guard let s = times.0 else { return nil }
        return day.atSecondsOfDay(s)
    }
}

public enum Schedule {
    /// Anchor day for a study task without steps.
    static func studyAnchor(_ t: TaskItem) -> Date {
        t.startTime ?? t.plannedDate ?? t.deadline
    }

    /// Today's plan list using the 06:00 study day (widget "오늘 할 일").
    public static func todayRows(_ tasks: [TaskItem], now: Date) -> [PlanRow] {
        let today = StudyTime.studyDay(now)
        var rows: [PlanRow] = []
        for t in tasks where t.isActive {
            let steps = t.steps
            if !steps.isEmpty {
                for s in steps {
                    guard let d = s.plannedDate else { continue }
                    if StudyTime.coversDay(d, s.plannedStart, s.plannedEnd, today) {
                        rows.append(PlanRow(task: t, step: s, day: d))
                    }
                }
                continue
            }
            guard t.effectiveKind == TaskKinds.study else { continue }
            let anchor = studyAnchor(t)
            let (s, e) = StudyTime.times(t, nil)
            let covers = StudyTime.coversDay(anchor, s, e, today)
            let completedToday = t.isCompleted && (t.completedAt.map { StudyTime.studyDay($0) == today } ?? false)
            let overdue = !t.isCompleted && t.deadline < now && StudyTime.studyDay(anchor) < today
            if (covers && (!t.isCompleted || completedToday)) || overdue {
                rows.append(PlanRow(task: t, step: nil, day: anchor))
            }
        }
        return rows.sorted { a, b in
            if a.isDone != b.isDone { return !a.isDone }
            switch (a.startAt, b.startAt) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.title < b.title
            }
        }
    }

    public static func tomorrowRows(_ tasks: [TaskItem], now: Date) -> [PlanRow] {
        let later = now.addingDays(1)
        return todayRows(tasks, now: later).filter { !$0.isDone && !isOverdueCarry($0, now: now) }
    }

    private static func isOverdueCarry(_ row: PlanRow, now: Date) -> Bool {
        row.step == nil && row.task.deadline < now
    }

    /// Exams, assignments and projects that are not finished, nearest first.
    public static func deadlines(_ tasks: [TaskItem], now: Date, includeDone: Bool = false) -> [TaskItem] {
        tasks.filter { t in
            t.isActive && TaskKinds.isOfficial(t.effectiveKind) && (includeDone || !t.isCompleted)
        }.sorted { $0.deadline < $1.deadline }
    }

    /// Calendar (midnight) entries for one date: used by the month view.
    public static func calendarRows(_ tasks: [TaskItem], day: Date, includeDone: Bool) -> [PlanRow] {
        var rows: [PlanRow] = []
        for t in tasks where t.isActive {
            if !includeDone && t.isCompleted { continue }
            let kind = t.effectiveKind
            if TaskKinds.isOfficial(kind) {
                if t.deadline.isSameDay(day) || (kind == TaskKinds.exam && t.startTime.map { $0.isSameDay(day) } == true) {
                    rows.append(PlanRow(task: t, step: nil, day: day))
                }
            }
            let steps = t.steps
            if !steps.isEmpty {
                for s in steps {
                    guard let d = s.plannedDate else { continue }
                    if !includeDone && (s.done || s.effectiveProgress == 100) { continue }
                    if StudyTime.calendarCoversDay(t, s, d, day) {
                        rows.append(PlanRow(task: t, step: s, day: d))
                    }
                }
            } else if kind == TaskKinds.study {
                let anchor = studyAnchor(t)
                if StudyTime.calendarCoversDay(t, nil, anchor, day) {
                    rows.append(PlanRow(task: t, step: nil, day: anchor))
                }
            }
        }
        return rows.sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
    }

    // MARK: Timetable intervals

    public enum IntervalKind: Equatable {
        case plan(String)
        case unavailable
    }

    public struct Interval: Identifiable, Equatable {
        public var id: String
        public var start: Date
        public var end: Date
        public var title: String
        public var kind: IntervalKind
        public var taskId: String?
        public var stepId: String?
        public var done: Bool
    }

    /// Timed intervals overlapping [from, until).
    public static func intervals(_ tasks: [TaskItem], blocks: [UnavailableBlock], from: Date, until: Date, includeDone: Bool) -> [Interval] {
        var out: [Interval] = []
        for t in tasks where t.isActive {
            let kind = t.effectiveKind
            let steps = t.steps
            for s in steps {
                guard let d = s.plannedDate, let a = s.plannedStart, let b = s.plannedEnd, StudyTime.duration(a, b) != nil else { continue }
                let done = s.done || s.effectiveProgress == 100
                if done && !includeDone { continue }
                let start = d.atSecondsOfDay(a)
                let end = StudyTime.endAt(d, a, b)
                if start < until && end > from {
                    let title = s.title.isEmpty ? t.title : "\(t.title) · \(s.title)"
                    out.append(Interval(id: t.id + "/" + s.id, start: start, end: end, title: title, kind: .plan(kind), taskId: t.id, stepId: s.id, done: done))
                }
            }
            if steps.isEmpty || kind == TaskKinds.exam, let start = t.startTime, (kind == TaskKinds.study || kind == TaskKinds.exam) {
                if t.isCompleted && !includeDone { continue }
                let end = t.deadline
                if end > start && start < until && end > from {
                    out.append(Interval(id: t.id, start: start, end: end, title: t.title, kind: .plan(kind), taskId: t.id, stepId: nil, done: t.isCompleted))
                }
            }
        }
        var day = from.startOfDay.addingDays(-1)
        while day < until {
            for b in blocks where b.matches(day) {
                let start = day.addingMinutes(b.startMinute)
                let endDay = b.endMinute <= b.startMinute ? day.addingDays(1) : day
                let end = endDay.addingMinutes(b.endMinute)
                if start < until && end > from {
                    out.append(Interval(id: "block-\(b.id)-\(Fmt.dayKey.string(from: day))", start: start, end: end, title: b.title, kind: .unavailable, taskId: nil, stepId: nil, done: false))
                }
            }
            day = day.addingDays(1)
        }
        return out
    }

    /// Titles that overlap a proposed slot (일정 겹침 경고).
    public static func conflicts(_ tasks: [TaskItem], blocks: [UnavailableBlock], start: Date, end: Date, ignoringTask: String?, ignoringStep: String? = nil) -> [String] {
        intervals(tasks, blocks: blocks, from: start, until: end, includeDone: false)
            .filter { iv in
                if let ignoringTask, iv.taskId == ignoringTask, ignoringStep == nil || iv.stepId == ignoringStep {
                    return false
                }
                return iv.start < end && iv.end > start
            }
            .map { iv in
                let range = Fmt.time.string(from: iv.start) + "–" + Fmt.time.string(from: iv.end)
                return iv.kind == .unavailable ? "공부 불가: \(iv.title) \(range)" : "\(iv.title) \(range)"
            }
    }

    // MARK: Lists

    public enum StatusFilter: String, CaseIterable, Identifiable {
        case active = "진행 중"
        case done = "완료"
        case overdue = "기한 초과"
        case archived = "보관"
        case all = "전체"
        public var id: String { rawValue }
    }

    public static func filter(_ tasks: [TaskItem], kind: String?, status: StatusFilter, search: String, now: Date) -> [TaskItem] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return tasks.filter { t in
            if t.removedFromSchedule { return false }
            if let kind, t.effectiveKind != kind { return false }
            switch status {
            case .active: if t.archived || t.isCompleted { return false }
            case .done: if t.archived || !t.isCompleted { return false }
            case .overdue: if t.archived || !t.isOverdue(now) { return false }
            case .archived: if !t.archived { return false }
            case .all: break
            }
            if q.isEmpty { return true }
            return t.title.lowercased().contains(q) || t.subject.lowercased().contains(q)
                || t.steps.contains { $0.title.lowercased().contains(q) }
        }.sorted { a, b in
            if a.isCompleted != b.isCompleted { return !a.isCompleted }
            let ra = TaskPriority.rank(a.priority)
            let rb = TaskPriority.rank(b.priority)
            if a.deadline != b.deadline { return a.deadline < b.deadline }
            return ra > rb
        }
    }

    /// Distinct subjects with aliases resolved (과목 자동 입력).
    public static func subjects(_ tasks: [TaskItem], aliases: [String: String]) -> [String] {
        var set = Set(tasks.map(\.subject).filter { !$0.isEmpty })
        for v in aliases.values { set.insert(v) }
        return set.sorted()
    }

    /// Finds a registered subject or alias inside a title.
    public static func recognizeSubject(_ title: String, subjects: [String], aliases: [String: String]) -> String? {
        let lower = title.lowercased()
        let aliasHit = aliases.sorted { $0.key.count > $1.key.count }.first { lower.contains($0.key.lowercased()) }
        if let aliasHit { return aliasHit.value }
        return subjects.sorted { $0.count > $1.count }.first { lower.contains($0.lowercased()) }
    }
}

// MARK: - Study totals

public enum StudyStats {
    /// Minutes from focus records whose study day is `day`.
    public static func focusMinutes(_ records: [FocusRecord], day: Date) -> Int {
        records.filter { StudyTime.studyDay($0.start) == day.startOfDay }.reduce(0) { $0 + $1.minutes }
    }

    /// Credited study minutes of a study day (StudyJournal ledger).
    public static func completedPlanMinutes(_ tasks: [TaskItem], day: Date) -> Int {
        StudyJournal.credited(tasks, day)
    }

    public static func bySubject(_ records: [FocusRecord], from: Date, until: Date) -> [SubjectMinutes] {
        var d: [String: Int] = [:]
        for r in records where r.start >= from && r.start < until {
            d[r.subject.isEmpty ? "기타" : r.subject, default: 0] += r.minutes
        }
        return d.sorted { $0.value > $1.value }.map { SubjectMinutes(name: $0.key, minutes: $0.value) }
    }
}

public struct SubjectMinutes: Identifiable, Equatable {
    public var name: String
    public var minutes: Int
    public var id: String { name }

    public init(name: String, minutes: Int) {
        self.name = name
        self.minutes = minutes
    }
}

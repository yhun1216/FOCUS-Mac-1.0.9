import Foundation

// MARK: - StudyDurationSegment (StudyDuration.cs)

/// Manual minutes replace the estimate for a specific newly completed interval.
public struct StudyDurationSegment: Equatable {
    public var from: Int
    public var to: Int
    public var minutes: Int

    public init(_ from: Int, _ to: Int, _ minutes: Int) {
        self.from = from
        self.to = to
        self.minutes = minutes
    }

    init?(json: JSONObject) {
        guard let f = json.int("From"), let t = json.int("To"), let m = json.int("Minutes") else { return nil }
        from = f
        to = t
        minutes = m
    }

    var json: JSONObject {
        var o = JSONObject()
        o.setInt("From", from)
        o.setInt("To", to)
        o.setInt("Minutes", minutes)
        return o
    }
}

// MARK: - DailyStudyGoal

/// A daily goal remains in today's ledger even when the unfinished work is
/// postponed. Estimates are progress-based, never presented as measured study.
public struct DailyStudyGoal: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    /// New goal with every Windows field, in the Windows order.
    public init(day: Date, stepId: String?, title: String, baseline: Int, current: Int, estimatedMinutes: Int) {
        var o = JSONObject()
        o.setRequiredDate("Day", day)
        o.setStr("StepId", stepId)
        o.setStr("Title", title)
        o.setInt("Baseline", baseline)
        o.setInt("Current", current)
        o.setInt("EstimatedMinutes", estimatedMinutes)
        o.setOptionalDate("PlannedStartAt", nil)
        o.setBool("Moved", false)
        o.setBool("Closed", false)
        o.setOptionalDate("MovedTo", nil)
        o.setOptionalInt("SliceWholeEstimate", nil)
        o.setInt("SliceOffsetMinutes", 0)
        o.setBool("CreditOnly", false)
        o.setOptionalInt("CreditBaseline", nil)
        o.setOptionalInt("CreditCurrent", nil)
        o.setOptionalInt("CreditEstimate", nil)
        o.setStr("CreditSubject", nil)
        o["ActualSegments"] = .null
        raw = o
    }

    public var day: Date {
        get { raw.date("Day") ?? .distantPast }
        set { raw.setRequiredDate("Day", newValue) }
    }

    public var stepId: String? {
        get { raw.str("StepId") }
        set { raw.setStr("StepId", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var baseline: Int {
        get { raw.int("Baseline") ?? 0 }
        set { raw.setInt("Baseline", newValue) }
    }

    public var current: Int {
        get { raw.int("Current") ?? 0 }
        set { raw.setInt("Current", newValue) }
    }

    public var estimatedMinutes: Int {
        get { raw.int("EstimatedMinutes") ?? 0 }
        set { raw.setInt("EstimatedMinutes", newValue) }
    }

    /// Original observed time-slot snapshot for time-band analysis.
    public var plannedStartAt: Date? {
        get { raw.date("PlannedStartAt") }
        set { raw.setOptionalDate("PlannedStartAt", newValue) }
    }

    public var moved: Bool {
        get { raw.bool("Moved") ?? false }
        set { raw.setBool("Moved", newValue) }
    }

    public var closed: Bool {
        get { raw.bool("Closed") ?? false }
        set { raw.setBool("Closed", newValue) }
    }

    public var movedTo: Date? {
        get { raw.date("MovedTo") }
        set { raw.setOptionalDate("MovedTo", newValue) }
    }

    public var sliceWholeEstimate: Int? {
        get { raw.int("SliceWholeEstimate") }
        set { raw.setOptionalInt("SliceWholeEstimate", newValue) }
    }

    public var sliceOffsetMinutes: Int {
        get { raw.int("SliceOffsetMinutes") ?? 0 }
        set { raw.setInt("SliceOffsetMinutes", newValue) }
    }

    public var creditOnly: Bool {
        get { raw.bool("CreditOnly") ?? false }
        set { raw.setBool("CreditOnly", newValue) }
    }

    public var creditBaseline: Int? {
        get { raw.int("CreditBaseline") }
        set { raw.setOptionalInt("CreditBaseline", newValue) }
    }

    public var creditCurrent: Int? {
        get { raw.int("CreditCurrent") }
        set { raw.setOptionalInt("CreditCurrent", newValue) }
    }

    public var creditEstimate: Int? {
        get { raw.int("CreditEstimate") }
        set { raw.setOptionalInt("CreditEstimate", newValue) }
    }

    public var creditSubject: String? {
        get { raw.str("CreditSubject") }
        set { raw.setStr("CreditSubject", newValue) }
    }

    /// nil = never entered (JSON null).
    public var actualSegments: [StudyDurationSegment]? {
        get {
            guard let list = raw["ActualSegments"]?.arrayValue else { return nil }
            return list.compactMap { $0.objectValue }.compactMap { StudyDurationSegment(json: $0) }
        }
        set {
            if let newValue {
                raw["ActualSegments"] = .array(newValue.map { .object($0.json) })
            } else {
                raw["ActualSegments"] = .null
            }
        }
    }

    /// Credited minutes (StudyDuration.Total).
    public var creditMinutes: Int {
        StudyDuration.total(self)
    }

    public var completion: Double {
        if baseline >= 100 {
            return clampD(Double(current) / 100, 0, 1)
        }
        return clampD(Double(current - baseline) / Double(100 - baseline), 0, 1)
    }

    public var planned: Double {
        Double(max(0, estimatedMinutes)) * Double(100 - clamp(baseline, 0, 100)) / 100
    }
}

// MARK: - StudyDuration

public enum StudyDuration {
    public static func total(_ goal: DailyStudyGoal) -> Int {
        let from = clamp(goal.creditBaseline ?? goal.baseline, 0, 100)
        let to = clamp(goal.creditCurrent ?? goal.current, from, 100)
        let estimate = goal.creditEstimate ?? goal.estimatedMinutes
        var total = StudyJournal.creditDelta(estimate, from, to)
        for s in goal.actualSegments ?? [] {
            if s.from < from || s.to <= s.from || s.to > 100 || s.minutes < 0 || s.from >= to { continue }
            let end = min(to, s.to)
            let actual = roundAway(Double(s.minutes) * Double(end - s.from) / Double(s.to - s.from))
            total += actual - StudyJournal.creditDelta(estimate, s.from, end)
        }
        return max(0, total)
    }

    public static func trim(_ goal: inout DailyStudyGoal, _ percent: Int) {
        guard let segments = goal.actualSegments else { return }
        var result: [StudyDurationSegment] = []
        for s in segments where s.from < percent && s.to > s.from {
            if s.to <= percent {
                result.append(s)
            } else {
                let minutes = roundAway(Double(s.minutes) * Double(percent - s.from) / Double(s.to - s.from))
                result.append(StudyDurationSegment(s.from, percent, minutes))
            }
        }
        goal.actualSegments = result
    }

    public static func record(_ goal: inout DailyStudyGoal, _ previous: Int, _ minutes: Int) {
        let from = max(previous, goal.creditBaseline ?? goal.baseline)
        let to = goal.creditCurrent ?? goal.current
        if to <= from || goal.closed || minutes < 0 || minutes > 100000 { return }
        trim(&goal, from)
        var list = goal.actualSegments ?? []
        list.append(StudyDurationSegment(from, to, minutes))
        goal.actualSegments = list
    }

    public static func valid(_ goal: DailyStudyGoal) -> Bool {
        guard let segments = goal.actualSegments else { return true }
        let from = clamp(goal.creditBaseline ?? goal.baseline, 0, 100)
        let to = clamp(goal.creditCurrent ?? goal.current, from, 100)
        var previous = from
        for segment in segments {
            if segment.from < previous || segment.to <= segment.from || segment.to > to || segment.minutes < 0 || segment.minutes > 100000 {
                return false
            }
            previous = segment.to
        }
        // A non-object entry would have been dropped by the getter; check raw count too.
        if let rawList = goal.raw["ActualSegments"]?.arrayValue, rawList.count != segments.count {
            return false
        }
        return true
    }

    public static func correct(_ goal: inout DailyStudyGoal, _ minutes: Int) -> Bool {
        let from = goal.creditBaseline ?? goal.baseline
        let to = goal.creditCurrent ?? goal.current
        if to <= from || minutes < 0 || minutes > 100000 { return false }
        goal.actualSegments = [StudyDurationSegment(from, to, minutes)]
        return true
    }
}

// MARK: - StudyMath

public enum StudyMath {
    /// Union length in minutes of intervals clipped to [a, b).
    public static func unionMinutes(_ intervals: [(Date, Date)], _ a: Date, _ b: Date) -> Double {
        var clipped: [(Date, Date)] = []
        for i in intervals {
            let s = i.0 > a ? i.0 : a
            let e = i.1 < b ? i.1 : b
            if e > s { clipped.append((s, e)) }
        }
        clipped.sort { $0.0 < $1.0 }
        var sum = 0.0
        var cursor = a
        for i in clipped {
            let start = i.0 > cursor ? i.0 : cursor
            if i.1 > start { sum += i.1.timeIntervalSince(start) / 60 }
            if i.1 > cursor { cursor = i.1 }
        }
        return sum
    }

    /// Plan achievement is the minimum score; logged time can improve it.
    public static func calculateScore(_ actual: Int, _ goal: Int, _ completion: Double?) -> Int {
        let time = clampD(Double(actual) / Double(max(1, goal)), 0, 1)
        let progress = clampD(completion ?? time, 0, 1)
        return clamp(roundEven(100 * max(progress, 0.6 * time + 0.4 * progress)), 0, 100)
    }
}

// MARK: - StudyJournal

public enum StudyJournal {
    public static func creditDelta(_ estimate: Int, _ baseline: Int, _ current: Int) -> Int {
        func rounded(_ percent: Int) -> Int {
            roundAway(Double(max(0, estimate)) * Double(clamp(percent, 0, 100)) / 100)
        }
        return max(0, rounded(current) - rounded(baseline))
    }

    /// Credited study minutes for a study day (life items excluded).
    public static func credited(_ tasks: [TaskItem], _ day: Date) -> Int {
        let d = day.startOfDay
        var sum = 0
        for t in tasks where t.countsAsStudy {
            for g in t.dailyGoals where g.day.startOfDay == d {
                sum += g.creditMinutes
            }
        }
        return sum
    }

    /// Subject → credited minutes (case-insensitive keys; first spelling kept).
    public static func creditedBySubject(_ tasks: [TaskItem], _ day: Date) -> [String: Int] {
        let d = day.startOfDay
        var result: [String: Int] = [:]
        var keys: [String: String] = [:]
        for t in tasks where t.countsAsStudy {
            for g in t.dailyGoals where g.day.startOfDay == d {
                let credit = g.creditSubject ?? ""
                let subject = credit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? t.subject : credit
                if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let lower = subject.lowercased()
                let key = keys[lower] ?? subject
                keys[lower] = key
                result[key, default: 0] += g.creditMinutes
            }
        }
        return result
    }

    /// Observe: create/update today's ledger rows from current progress.
    /// Returns true when anything changed.
    @discardableResult
    public static func observe(_ tasks: inout [TaskItem], _ now: Date, captureCredit: Bool = false) -> Bool {
        var changed = false
        let day = StudyTime.studyDay(now)
        for index in tasks.indices {
            let task = tasks[index]
            if task.archived || !task.countsAsStudy { continue }
            var goals = task.dailyGoals
            var taskChanged = false

            func track(_ taskStep: TaskStep?, _ stepId: String?, _ title: String, _ planned: Date, _ percent: Int, _ estimate: Int, _ creditPercent: Int) {
                let slot = StudyTime.times(task, taskStep)
                let reportDay = StudyTime.reportDay(planned, slot.0, slot.1)
                let allocation = StudyTime.allocate(planned, slot.0, slot.1, estimate, estimate)
                let portion = allocation.first { $0.day == day }
                var goalIndex = goals.firstIndex { $0.day.startOfDay == day && $0.stepId == stepId }

                func slicePercent(_ g: DailyStudyGoal) -> Int {
                    guard let whole = g.sliceWholeEstimate, g.estimatedMinutes > 0 else { return percent }
                    let completed = whole - TaskItem.remaining(whole, percent)
                    let completedPortion = clamp(completed - g.sliceOffsetMinutes, 0, g.estimatedMinutes)
                    return completedPortion * 100 / g.estimatedMinutes
                }

                func offsetBefore() -> Int {
                    allocation.filter { $0.day < day }.reduce(0) { $0 + $1.minutes }
                }

                if goalIndex == nil && !task.archived && (portion != nil || captureCredit) {
                    let previousHigh = goals
                        .filter { $0.stepId == stepId && $0.day.startOfDay < day }
                        .map { $0.creditCurrent ?? ($0.sliceWholeEstimate != nil ? 0 : $0.current) }
                        .max() ?? 0
                    var goal = DailyStudyGoal(day: day, stepId: stepId, title: title, baseline: percent, current: percent, estimatedMinutes: max(0, estimate))
                    goal.creditOnly = portion == nil
                    goal.creditBaseline = max(creditPercent, previousHigh)
                    goal.creditCurrent = creditPercent
                    goal.creditEstimate = max(0, estimate)
                    goal.creditSubject = task.subject
                    goal.plannedStartAt = portion?.startAt
                    if let portion, allocation.count > 1, portion.minutes > 0 {
                        goal.sliceWholeEstimate = max(0, estimate)
                        goal.sliceOffsetMinutes = offsetBefore()
                        goal.estimatedMinutes = portion.minutes
                        let sp = slicePercent(goal)
                        goal.baseline = sp
                        goal.current = sp
                    }
                    goals.append(goal)
                    goalIndex = goals.count - 1
                    taskChanged = true
                }
                guard let gi = goalIndex else { return }
                var goal = goals[gi]
                // Only the explicit close-undo action reopens a sealed goal.
                if goal.closed { return }
                var local = false
                if goal.creditBaseline == nil && goal.sliceWholeEstimate == nil {
                    goal.creditBaseline = goal.baseline
                    goal.creditCurrent = goal.current
                    goal.creditEstimate = goal.estimatedMinutes > 0 ? goal.estimatedMinutes : max(0, estimate)
                    goal.creditSubject = task.subject
                    local = true
                }
                if goal.creditBaseline != nil && goal.creditCurrent != creditPercent {
                    StudyDuration.trim(&goal, creditPercent)
                    goal.creditCurrent = creditPercent
                    local = true
                }
                if (goal.creditSubject ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !task.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    goal.creditSubject = task.subject
                    local = true
                }
                if goal.creditEstimate == 0 && estimate > 0 {
                    goal.creditEstimate = estimate
                    local = true
                }
                if goal.creditOnly {
                    guard let portion else {
                        if local {
                            goals[gi] = goal
                            taskChanged = true
                        }
                        return
                    }
                    goal.creditOnly = false
                    goal.current = percent
                    goal.estimatedMinutes = max(0, estimate)
                    if allocation.count > 1 && portion.minutes > 0 {
                        goal.sliceWholeEstimate = estimate
                        goal.sliceOffsetMinutes = offsetBefore()
                        goal.estimatedMinutes = portion.minutes
                        let sp = slicePercent(goal)
                        goal.baseline = sp
                        goal.current = sp
                    }
                    local = true
                }
                if goal.estimatedMinutes <= 0 && estimate > 0, let portion {
                    goal.estimatedMinutes = allocation.count > 1 ? portion.minutes : estimate
                    if allocation.count > 1 && portion.minutes > 0 {
                        goal.sliceWholeEstimate = estimate
                        goal.sliceOffsetMinutes = offsetBefore()
                    }
                    local = true
                }
                let current = slicePercent(goal)
                let moved = portion == nil && reportDay > day && percent < 100
                let movedTo: Date? = moved ? planned.startOfDay : nil
                if goal.current != current || goal.moved != moved || goal.movedTo != movedTo {
                    goal.current = current
                    goal.moved = moved
                    goal.movedTo = movedTo
                    local = true
                }
                if local {
                    goals[gi] = goal
                    taskChanged = true
                }
            }

            let steps = task.steps
            if steps.isEmpty {
                let credit = task.effectiveKind == TaskKinds.study ? task.overallProgress : clamp(task.progressPercent, 0, 100)
                track(nil, nil, task.title, WorkloadPlan.defaultDay(task), task.overallProgress, StudyTime.effectiveEstimate(task), credit)
            } else {
                for step in steps {
                    let percent = task.isCompleted ? 100 : step.effectiveProgress
                    track(step, step.id, task.title + " · " + step.title, step.plannedDate ?? WorkloadPlan.defaultDay(task), percent, step.effectiveEstimatedMinutes, step.effectiveProgress)
                }
            }
            if taskChanged {
                tasks[index].dailyGoals = goals
                changed = true
            }
        }
        return changed
    }
}

// MARK: - ProgressChange / DailyCloseChange

/// One row of the 진행률 dialog (§3.6). `stepId` nil = the task itself.
public struct ProgressChange: Equatable {
    public var stepId: String?
    public var percent: Int
    public var plannedDate: Date
    public var timeEdit: StudyTimeEdit?
    public var reason: String

    public init(stepId: String?, percent: Int, plannedDate: Date, timeEdit: StudyTimeEdit? = nil, reason: String = "") {
        self.stepId = stepId
        self.percent = percent
        self.plannedDate = plannedDate
        self.timeEdit = timeEdit
        self.reason = reason
    }
}

/// One row of the 오늘 공부 마감 dialog (§3.10).
public struct DailyCloseChange: Equatable {
    public var row: StudyPlanRow
    public var percent: Int
    public var date: Date
    public var reason: String

    public init(row: StudyPlanRow, percent: Int, date: Date, reason: String = "") {
        self.row = row
        self.percent = percent
        self.date = date
        self.reason = reason
    }
}

// MARK: - StudyPlanRow

/// A plan row (task or one of its steps) on a day, optionally a closed ledger record.
public struct StudyPlanRow: Identifiable, Equatable {
    public var task: TaskItem
    public var step: TaskStep?
    public var day: Date
    public var closedGoal: DailyStudyGoal?

    public init(task: TaskItem, step: TaskStep?, day: Date, closedGoal: DailyStudyGoal? = nil) {
        self.task = task
        self.step = step
        self.day = day
        self.closedGoal = closedGoal
    }

    public var id: String { key }

    public var title: String {
        if let g = closedGoal { return g.title }
        if let step { return task.title + " · " + step.title }
        return task.title
    }

    public var percent: Int {
        if let g = closedGoal { return g.current }
        if task.isCompleted { return 100 }
        return step?.effectiveProgress ?? task.overallProgress
    }

    public var checked: Bool {
        closedGoal != nil || percent == 100
    }

    public var postponedCount: Int {
        PostponementLog.count(task, closedGoal?.stepId ?? step?.id)
    }

    public var minutes: Int {
        if checked { return 0 }
        return step?.remainingMinutes ?? task.remainingEstimatedMinutes
    }

    public var key: String {
        task.id + ":" + (step?.id ?? "parent") + ":" + Fmt.compactDay.string(from: day) + ":" + (closedGoal != nil ? "closed" : "live")
    }

    /// StudyPlanRow.Steps: steps of non-study tasks plus closed ledger rows of `today`.
    public static func steps(_ tasks: [TaskItem], _ today: Date, studyDay: Bool = false) -> [StudyPlanRow] {
        var rows: [StudyPlanRow] = []
        let todayDate = today.startOfDay
        for task in tasks {
            if task.removedFromSchedule { continue }
            let steps = task.steps
            if task.effectiveKind != TaskKinds.study {
                for step in steps {
                    rows.append(StudyPlanRow(task: task, step: step, day: (step.plannedDate ?? WorkloadPlan.defaultDay(task)).startOfDay))
                }
            }
            let postponements = task.postponements
            for goal in task.dailyGoals where goal.closed && !goal.creditOnly {
                var actualDay = goal.day.startOfDay
                if let movedTo = goal.movedTo?.startOfDay,
                   let e = postponements.last(where: { $0.stepId == goal.stepId && PostponementLog.eventDay($0) == goal.day.startOfDay && $0.to.startOfDay == movedTo }) {
                    actualDay = e.from.startOfDay
                }
                if studyDay { actualDay = goal.day.startOfDay }
                if actualDay != todayDate { continue }
                let step = steps.first { goal.stepId != nil && $0.id == goal.stepId }
                if goal.moved || (goal.stepId == nil && task.effectiveKind != TaskKinds.study) || (goal.stepId != nil && step == nil) {
                    rows.append(StudyPlanRow(task: task, step: step, day: actualDay, closedGoal: goal))
                }
            }
        }
        return rows
    }

    static func pending(_ tasks: [TaskItem]) -> [StudyPlanRow] {
        var rows: [StudyPlanRow] = []
        for t in tasks where !t.isCompleted && !t.archived {
            let steps = t.steps
            if steps.isEmpty {
                rows.append(StudyPlanRow(task: t, step: nil, day: WorkloadPlan.defaultDay(t)))
            } else {
                for s in steps {
                    rows.append(StudyPlanRow(task: t, step: s, day: (s.plannedDate ?? WorkloadPlan.defaultDay(t)).startOfDay))
                }
            }
        }
        return rows.filter { !$0.checked }
    }

    /// Unchecked rows covering the 06:00 study day `day`.
    public static func due(_ tasks: [TaskItem], _ day: Date) -> [StudyPlanRow] {
        pending(tasks).filter { StudyTime.coversDay($0.task, $0.step, $0.day, day) }
    }

    /// Unchecked rows covering the midnight calendar date `day`.
    public static func dueCalendar(_ tasks: [TaskItem], _ day: Date) -> [StudyPlanRow] {
        pending(tasks).filter { StudyTime.calendarCoversDay($0.task, $0.step, $0.day, day) }
    }

    /// (done, total) for the widget fold/mini counter.
    public static func todayCounts(_ tasks: [TaskItem], _ dayIn: Date) -> (done: Int, total: Int) {
        let day = dayIn.startOfDay
        var items: [String: Bool] = [:]
        func key(_ t: String, _ s: String?) -> String {
            t + "\u{1}" + (s ?? "\u{0}")
        }
        func tryAdd(_ k: String, _ v: Bool) {
            if items[k] == nil {
                items[k] = v
            }
        }
        func set(_ k: String, _ v: Bool) {
            items[k] = v
        }
        for t in tasks {
            if t.removedFromSchedule { continue }
            for e in t.postponements where PostponementLog.eventDay(e) == day && (e.studyFromDay ?? e.from.startOfDay) == day {
                tryAdd(key(t.id, e.stepId), false)
            }
            let steps = t.steps
            if steps.isEmpty {
                if StudyTime.coversDay(t, nil, WorkloadPlan.defaultDay(t), day) {
                    set(key(t.id, nil), t.overallProgress >= 100)
                }
            } else {
                for s in steps where StudyTime.coversDay(t, s, s.plannedDate ?? WorkloadPlan.defaultDay(t), day) {
                    set(key(t.id, s.id), t.isCompleted || s.effectiveProgress >= 100)
                }
            }
        }
        return (items.values.filter { $0 }.count, items.count)
    }

    /// Rows the 오늘 공부 마감 dialog asks about.
    public static func dueForClose(_ tasks: [TaskItem], _ day: Date, now: Date) -> [StudyPlanRow] {
        due(tasks, day).filter { $0.task.countsAsStudy && canClose($0.task, $0.step, $0.day, day, now) }
    }

    /// An overnight session belongs to the day it finishes for the end-of-day checkoff.
    public static func canClose(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date, _ now: Date) -> Bool {
        let slot = StudyTime.times(task, step)
        if StudyTime.reportDay(anchor, slot.0, slot.1) != day.startOfDay { return false }
        if let s = slot.0, let e = slot.1, StudyTime.duration(s, e) != nil {
            let finish = StudyTime.endAt(anchor, s, e)
            if finish.startOfDay > now.startOfDay || (anchor.startOfDay > day.startOfDay && finish > now) {
                return false
            }
        }
        return true
    }
}

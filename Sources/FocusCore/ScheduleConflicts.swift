import Foundation

/// Civil-time interval of a plan; end is exclusive (adjacent blocks do not collide).
public struct CalendarSlot: Equatable {
    public var key: String
    public var taskId: String
    public var stepId: String?
    public var title: String
    public var kind: String
    public var start: Date
    public var end: Date
    public var fixed: Bool
    public var official: Bool
    public var completed: Bool

    public init(key: String, taskId: String, stepId: String?, title: String, kind: String, start: Date, end: Date, fixed: Bool, official: Bool = false, completed: Bool = false) {
        self.key = key
        self.taskId = taskId
        self.stepId = stepId
        self.title = title
        self.kind = kind
        self.start = start
        self.end = end
        self.fixed = fixed
        self.official = official
        self.completed = completed
    }
}

public enum ScheduleConflicts {
    public struct Conflict: Equatable {
        public var left: CalendarSlot
        public var right: CalendarSlot
        public var start: Date
        public var end: Date

        public var key: String {
            let s = Int64((start.timeIntervalSince1970 * 1000).rounded())
            let e = Int64((end.timeIntervalSince1970 * 1000).rounded())
            if left.key < right.key {
                return "\(left.key)|\(right.key)|\(s)|\(e)"
            }
            return "\(right.key)|\(left.key)|\(s)|\(e)"
        }

        /// "{A} ↔ {B} · MM.dd HH:mm–MM.dd HH:mm"
        public var description: String {
            "\(left.title) ↔ \(right.title) · \(Fmt.monthDayTime.string(from: start))–\(Fmt.monthDayTime.string(from: end))"
        }
    }

    public static func key(_ taskId: String, _ stepId: String?) -> String {
        taskId + ":" + (stepId ?? "parent")
    }

    public static func fixed(_ task: TaskItem, _ step: TaskStep?) -> Bool {
        step?.scheduleFixed ?? task.scheduleFixed
    }

    /// Timed slots. Exams add an official slot (start–end).
    public static func slots(_ tasks: [TaskItem], includeCompleted: Bool = false, calendarHistory: Bool = false) -> [CalendarSlot] {
        var result: [CalendarSlot] = []
        for task in tasks {
            let visible = calendarHistory ? ScheduleArchive.calendarVisible(task) : (!task.archived && !task.removedFromSchedule)
            if !visible { continue }
            let kind = task.effectiveKind
            if kind == TaskKinds.exam, let start = task.startTime, task.deadline > start, !task.isCompleted || includeCompleted {
                result.append(CalendarSlot(key: task.id + ":official", taskId: task.id, stepId: nil, title: task.title + " (시험)", kind: TaskKinds.exam, start: start, end: task.deadline, fixed: true, official: true, completed: task.isCompleted))
            }
            if task.isCompleted && !includeCompleted { continue }
            let steps = task.steps
            var list: [TaskStep?] = []
            if !steps.isEmpty {
                list = steps.map { Optional($0) }
            } else if kind == TaskKinds.study {
                list = [nil]
            }
            let overall = task.overallProgress
            for step in list {
                let completed = task.isCompleted || (step?.effectiveProgress ?? overall) >= 100
                if completed && !includeCompleted { continue }
                let date = step?.plannedDate ?? WorkloadPlan.defaultDay(task)
                let (a, b) = StudyTime.times(task, step)
                guard let start = a, let end = b, StudyTime.duration(start, end) != nil else { continue }
                let title = step == nil ? task.title : task.title + " · " + (step?.title ?? "")
                result.append(CalendarSlot(key: key(task.id, step?.id), taskId: task.id, stepId: step?.id, title: title,
                                           kind: task.displayKind, start: date.startOfDay.adding(seconds: start),
                                           end: StudyTime.endAt(date, start, end), fixed: fixed(task, step), official: false, completed: completed))
            }
        }
        return result
    }

    static func uniqueKeys(_ slots: [CalendarSlot], _ blocks: [UnavailableBlock]) -> Bool {
        var keys = Set<String>()
        for s in slots {
            if s.taskId.isEmpty || s.key.contains("|") || s.key.hasPrefix("block:") || s.key == "live-focus" { return false }
            if keys.contains(s.key) { return false }
            keys.insert(s.key)
        }
        return blocks.allSatisfy { !$0.title.contains("|") }
    }

    /// Every overlapping pair (plans, blocks, optional live focus).
    public static func find(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], now: Date? = nil, liveEnd: Date? = nil, liveKey: String? = nil) -> [Conflict] {
        findSlots(slots(tasks), blocks, now: now, liveEnd: liveEnd, liveKey: liveKey)
    }

    private static func stableSorted(_ slots: [CalendarSlot]) -> [CalendarSlot] {
        slots.enumerated().sorted { x, y in
            if x.element.start != y.element.start { return x.element.start < y.element.start }
            return x.offset < y.offset
        }.map { $0.element }
    }

    static func findSlots(_ input: [CalendarSlot], _ blocks: [UnavailableBlock], now: Date? = nil, liveEnd: Date? = nil, liveKey: String? = nil) -> [Conflict] {
        let slots = stableSorted(input)
        let unique = uniqueKeys(slots, blocks)
        var blockDays: [Date: [CalendarSlot]] = [:]
        func blocksOn(_ day: Date) -> [CalendarSlot] {
            if let cached = blockDays[day] { return cached }
            var list: [CalendarSlot] = []
            var seen = Set<String>()
            for b in StudyAvailability.slices(blocks, day) {
                let from = day.addingMinutes(b.start)
                let to = day.addingMinutes(b.end)
                let k = "block:\(b.title):\(Int64(from.timeIntervalSince1970)):\(Int64(to.timeIntervalSince1970))"
                if unique {
                    if seen.contains(k) { continue }
                    seen.insert(k)
                }
                list.append(CalendarSlot(key: k, taskId: "", stepId: nil, title: b.title + " (공부 불가)", kind: "불가", start: from, end: to, fixed: true))
            }
            blockDays[day] = list
            return list
        }
        var result: [Conflict] = []
        func add(_ a: CalendarSlot, _ b: CalendarSlot) {
            let from = a.start > b.start ? a.start : b.start
            let to = a.end < b.end ? a.end : b.end
            if from < to {
                result.append(Conflict(left: a, right: b, start: from, end: to))
            }
        }
        var live: CalendarSlot?
        if let n = now, let z = liveEnd, n < z {
            live = CalendarSlot(key: "live-focus", taskId: "", stepId: nil, title: "진행 중인 집중", kind: "집중", start: n, end: z, fixed: true)
        }
        for i in slots.indices {
            let a = slots[i]
            var j = i + 1
            while j < slots.count && slots[j].start < a.end {
                add(a, slots[j])
                j += 1
            }
            var day = a.start.startOfDay
            while day < a.end {
                for b in blocksOn(day) {
                    add(a, b)
                }
                day = day.addingDays(1)
            }
            if let live, a.key != liveKey {
                add(a, live)
            }
        }
        var output = result
        if !unique {
            var seen = Set<String>()
            output = result.filter { c in
                let k = c.key
                if seen.contains(k) { return false }
                seen.insert(k)
                return true
            }
        }
        return output.enumerated().sorted { x, y in
            if x.element.start != y.element.start { return x.element.start < y.element.start }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Task ids whose fixed (non-official) slot touches any other interval or block.
    public static func fixedConflictingTasks(_ slots: [CalendarSlot], _ blocks: [UnavailableBlock]) -> Set<String> {
        var affected = Set<String>()
        if !slots.contains(where: { $0.fixed && !$0.official }) { return affected }
        if !uniqueKeys(slots, blocks) {
            for c in findSlots(slots, blocks) {
                if c.left.fixed && !c.left.official { affected.insert(c.left.taskId) }
                if c.right.fixed && !c.right.official { affected.insert(c.right.taskId) }
            }
            return affected
        }
        let ordered = stableSorted(slots)
        var blockDays: [Date: [StudyAvailability.BlockSlice]] = [:]
        var maxEnd = Date.distantPast
        for i in ordered.indices {
            let slot = ordered[i]
            if slot.fixed && !slot.official && !affected.contains(slot.taskId) {
                var overlaps = maxEnd > slot.start || (i + 1 < ordered.count && ordered[i + 1].start < slot.end)
                var day = slot.start.startOfDay
                while !overlaps && day < slot.end {
                    let slices: [StudyAvailability.BlockSlice]
                    if let cached = blockDays[day] {
                        slices = cached
                    } else {
                        slices = StudyAvailability.slices(blocks, day)
                        blockDays[day] = slices
                    }
                    overlaps = slices.contains { b in
                        b.end > b.start && slot.start < day.addingMinutes(b.end) && slot.end > day.addingMinutes(b.start)
                    }
                    day = day.addingDays(1)
                }
                if overlaps { affected.insert(slot.taskId) }
            }
            if slot.end > maxEnd { maxEnd = slot.end }
        }
        return affected
    }

    /// Conflicts present after a change that were not present before (겹침 경고 §3.12).
    public static func newConflicts(_ before: [TaskItem], _ after: [TaskItem], _ oldBlocks: [UnavailableBlock], _ newBlocks: [UnavailableBlock], now: Date? = nil, liveEnd: Date? = nil, liveKey: String? = nil) -> [Conflict] {
        let old = Set(find(before, oldBlocks, now: now, liveEnd: liveEnd, liveKey: liveKey).map(\.key))
        return find(after, newBlocks, now: now, liveEnd: liveEnd, liveKey: liveKey).filter { !old.contains($0.key) }
    }
}

// MARK: - ScheduleArchive

/// Archived completed work stays in calendar projections only.
public enum ScheduleArchive {
    public static func isArchived(_ task: TaskItem) -> Bool {
        task.archived && task.isCompleted && !task.removedFromSchedule
    }

    public static func calendarVisible(_ task: TaskItem) -> Bool {
        !task.removedFromSchedule && (!task.archived || isArchived(task))
    }

    public static func calendarTasks(_ history: [TaskItem]) -> [TaskItem] {
        history.filter(calendarVisible)
    }

    public static func listTasks(_ history: [TaskItem], archived: Bool) -> [TaskItem] {
        history.filter { archived ? isArchived($0) : (!$0.archived && !$0.removedFromSchedule) }
    }
}

// MARK: - ScheduleScope

/// nil calendar date = all current schedules. Never use the widget's TodayOnly for the manager list.
public enum ScheduleScope {
    public static func planMatches(_ plan: StudyPlanRow, _ date: Date?) -> Bool {
        guard let date else { return true }
        if plan.closedGoal != nil {
            return plan.day.startOfDay == date.startOfDay
        }
        return StudyTime.calendarCoversDay(plan.task, plan.step, plan.day, date)
    }

    /// Widget 오늘: today's planned study plus every outstanding official deadline.
    public static func widgetMatches(_ task: TaskItem, _ now: Date, todayOnly: Bool) -> Bool {
        if task.archived { return false }
        if !todayOnly { return true }
        let today = StudyTime.studyDay(now)
        if task.effectiveKind == TaskKinds.study {
            return StudyTime.coversDay(task, nil, WorkloadPlan.defaultDay(task), today)
        }
        if !task.isCompleted { return true }
        if StudyTime.studyDay(WorkloadPlan.cutoff(task)) == today { return true }
        if StudyTime.coversDay(task, nil, WorkloadPlan.defaultDay(task), today) { return true }
        return task.steps.contains { StudyTime.coversDay(task, $0, $0.plannedDate ?? WorkloadPlan.defaultDay(task), today) }
    }

    public static let todayStudyPreviewTarget = 3

    /// "내일" preview: fills up to 3 actual-study rows when today has fewer.
    public static func tomorrowPreview(_ tasks: [TaskItem], _ now: Date, todayOnly: Bool) -> [StudyPlanRow] {
        let day = StudyTime.studyDay(now)
        if !todayOnly { return [] }
        let active = tasks.filter { !$0.archived }
        func actualStudy(_ row: StudyPlanRow) -> Bool {
            row.task.effectiveKind == TaskKinds.study || row.step != nil
        }
        let today = StudyPlanRow.due(active, day).filter(actualStudy)
        let needed = max(0, todayStudyPreviewTarget - today.count)
        if needed == 0 { return [] }
        let rows = StudyPlanRow.due(active, day.addingDays(1))
            .filter(actualStudy)
            .filter { !StudyTime.coversDay($0.task, $0.step, $0.day, day) }
        let sorted = rows.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.day != b.day { return a.day < b.day }
            let sa = StudyTime.times(a.task, a.step).0 ?? 86400
            let sb = StudyTime.times(b.task, b.step).0 ?? 86400
            if sa != sb { return sa < sb }
            let ra = TaskPriority.rank(a.task.priority)
            let rb = TaskPriority.rank(b.task.priority)
            if ra != rb { return ra > rb }
            let c = a.title.localizedCompare(b.title)
            if c != .orderedSame { return c == .orderedAscending }
            return x.offset < y.offset
        }.map { $0.element }
        return Array(sorted.prefix(needed))
    }

    public static func taskMatches(_ task: TaskItem, _ date: Date?) -> Bool {
        guard let date else { return true }
        if task.effectiveKind == TaskKinds.study {
            return StudyTime.calendarCoversDay(task, nil, WorkloadPlan.defaultDay(task), date)
        }
        return WorkloadPlan.cutoff(task).startOfDay == date.startOfDay
    }
}

// MARK: - ScheduleBatch (공부 계획 일괄 편집 §3.17, move/resize apply)

public enum ScheduleBatch {
    public struct Selection: Hashable {
        public var taskId: String
        public var stepId: String?

        public init(taskId: String, stepId: String?) {
            self.taskId = taskId
            self.stepId = stepId
        }
    }

    public struct Edit: Equatable {
        public var target: Selection
        public var shiftDays: Int
        /// nil = keep, true = 시간 고정, false = 고정 해제.
        public var fixed: Bool?
        /// nil = keep.
        public var priority: String?
        /// Explicit new start/end (timetable drag/resize).
        public var newStart: Date?
        public var newEnd: Date?

        public init(target: Selection, shiftDays: Int, fixed: Bool?, priority: String?, newStart: Date? = nil, newEnd: Date? = nil) {
            self.target = target
            self.shiftDays = shiftDays
            self.fixed = fixed
            self.priority = priority
            self.newStart = newStart
            self.newEnd = newEnd
        }
    }

    public struct Change: Equatable {
        public var edit: Edit
        public var before: TaskItem
        public var after: TaskItem
        public var oldStep: TaskStep?
        public var newStep: TaskStep?

        public var oldDay: Date { oldStep?.plannedDate ?? WorkloadPlan.defaultDay(before) }
        public var newDay: Date { newStep?.plannedDate ?? WorkloadPlan.defaultDay(after) }

        public var title: String {
            oldStep == nil ? before.title : before.title + " · " + (oldStep?.title ?? "")
        }

        public func describe() -> String {
            func format(_ t: TaskItem, _ step: TaskStep?, _ day: Date) -> String {
                let time = StudyTime.times(t, step)
                let fixedText = ScheduleConflicts.fixed(t, step) ? "고정" : "자동 배치 가능"
                return "\(Fmt.md.string(from: day)) \(StudyTime.range(time.0, time.1)) · \(fixedText) · \(TaskPriority.display(t.priority))"
            }
            return "\(title)\n  \(format(before, oldStep, oldDay)) → \(format(after, newStep, newDay))"
        }
    }

    public struct Preview: Equatable {
        public var proposed: [TaskItem]
        public var changes: [Change]
    }

    public static func eligible(_ tasks: [TaskItem]) -> [Selection] {
        var result: [Selection] = []
        for task in tasks where !task.archived && !task.isCompleted {
            let steps = task.steps
            if steps.isEmpty {
                if task.effectiveKind == TaskKinds.study && task.overallProgress < 100 {
                    result.append(Selection(taskId: task.id, stepId: nil))
                }
            } else {
                for step in steps where step.effectiveProgress < 100 {
                    result.append(Selection(taskId: task.id, stepId: step.id))
                }
            }
        }
        return result
    }

    /// Only user-controlled schedule fields (timer ticks and journal observation don't count).
    public static func signature(_ task: TaskItem) -> String {
        var o = JSONObject()
        for k in ["Id", "Title", "Subject", "Kind", "Category", "HasDeadline", "Archived", "IsCompleted", "ProgressPercent", "Priority", "ScheduleFixed", "PlannedDate", "StartTime", "Deadline", "GoalDeadline", "PreparationDate", "EstimatedMinutes", "Steps"] {
            o[k] = task.raw[k] ?? .null
        }
        return String(decoding: JSONWriter.data(.object(o)), as: UTF8.self)
    }

    /// Builds a non-mutating preview, or returns (nil, error).
    public static func tryBuild(_ tasks: [TaskItem], _ edits: [Edit], now: Date, liveTaskId: String?) -> (Preview?, String) {
        let original = tasks
        var proposed = tasks
        if !DayCloseCheckpoint.hasUniqueIds(original) {
            return (nil, "중복 일정 식별자가 있어 변경할 수 없습니다.")
        }
        let allowed = Set(eligible(original))
        let targets = edits.map(\.target)
        if edits.isEmpty || Set(targets).count != edits.count || edits.contains(where: { !allowed.contains($0.target) }) {
            return (nil, "선택한 공부 계획이 없거나 변경되었습니다.")
        }
        var priorities: [String: Set<String>] = [:]
        for e in edits {
            if let p = e.priority {
                priorities[e.target.taskId, default: []].insert(p)
            }
        }
        if priorities.values.contains(where: { $0.count > 1 }) {
            return (nil, "같은 상위 일정의 우선순위는 하나만 지정하세요.")
        }
        var changes: [Change] = []
        for edit in edits {
            guard let old = original.first(where: { $0.id == edit.target.taskId }),
                  let di = proposed.firstIndex(where: { $0.id == old.id }) else {
                return (nil, "선택한 공부 계획이 없거나 변경되었습니다.")
            }
            var draft = proposed[di]
            let step = old.step(edit.target.stepId)
            if old.id == liveTaskId {
                return (nil, old.title + " · 진행 중인 집중 세션을 먼저 종료하세요.")
            }
            let move = edit.shiftDays != 0 || edit.newStart != nil || edit.newEnd != nil
            if move && ScheduleConflicts.fixed(old, step) && edit.fixed != false {
                return (nil, old.title + " · 고정된 시간을 먼저 해제하세요.")
            }
            if let p = edit.priority, !TaskPriority.all.contains(p) {
                return (nil, "우선순위를 확인하세요.")
            }
            if let p = edit.priority {
                draft.priority = p
            }
            if let locked = edit.fixed {
                if let sid = edit.target.stepId {
                    draft.updateStep(sid) { $0.scheduleFixed = locked }
                } else {
                    draft.scheduleFixed = locked
                }
            }
            if move {
                let day = (step?.plannedDate ?? WorkloadPlan.defaultDay(old)).startOfDay
                var dest = day.addingDays(edit.shiftDays)
                var (start, end) = StudyTime.times(old, step)
                if edit.newStart != nil || edit.newEnd != nil {
                    guard let a = edit.newStart, let b = edit.newEnd, b > a, b.timeIntervalSince(a) < 86400, b.secondComponent == 0, a.secondComponent == 0 else {
                        return (nil, "시작·종료 시각을 확인하세요.")
                    }
                    dest = a.startOfDay
                    start = Int(a.timeOfDaySeconds)
                    end = Int(b.timeOfDaySeconds)
                }
                if dest < now.startOfDay || (old.preparationDate.map { dest < $0.startOfDay } ?? false) {
                    return (nil, old.title + " · 새 날짜는 오늘 및 준비 시작일 이후여야 합니다.")
                }
                var finish: Date?
                if let s = start, let e = end {
                    finish = StudyTime.endAt(dest, s, e)
                }
                if let s = start, dest.startOfDay.adding(seconds: s) < now {
                    return (nil, old.title + " · 이미 지나간 시간으로 옮길 수 없습니다.")
                }
                if old.effectiveKind != TaskKinds.study {
                    var cutoff = WorkloadPlan.cutoff(old)
                    if let goal = old.goalDeadline, goal < cutoff { cutoff = goal }
                    if dest > cutoff.startOfDay || (finish.map { $0 > cutoff } ?? false) {
                        return (nil, old.title + " · 공식 기한 또는 개인 목표 마감 이후로 옮길 수 없습니다.")
                    }
                }
                if let sid = edit.target.stepId {
                    draft.updateStep(sid) { s in
                        s.plannedDate = dest
                        s.plannedStart = start
                        s.plannedEnd = end
                    }
                } else {
                    draft.plannedDate = dest
                    StudyTime.moveStudy(&draft, dest)
                    if let ns = edit.newStart, let ne = edit.newEnd {
                        draft.startTime = ns
                        draft.deadline = ne
                    }
                    draft.alertStage = 0
                }
            }
            proposed[di] = draft
            changes.append(Change(edit: edit, before: old, after: draft, oldStep: step, newStep: draft.step(edit.target.stepId)))
        }
        // Each Change.after reflects the draft at the time of its edit; refresh to the final draft.
        for i in changes.indices {
            if let latest = proposed.first(where: { $0.id == changes[i].before.id }) {
                changes[i].after = latest
                changes[i].newStep = latest.step(changes[i].edit.target.stepId)
            }
        }
        return (Preview(proposed: proposed, changes: changes), "")
    }
}

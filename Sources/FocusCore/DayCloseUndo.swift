import Foundation

/// Fields of one step that day closing can change (DayCloseStepState).
public struct DayCloseStepState: Equatable {
    public var id: String
    public var progress: Int
    public var done: Bool
    public var day: Date?
    public var start: Int?
    public var end: Int?
    public var estimate: Int

    var json: JSONObject {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setInt("Progress", progress)
        o.setBool("Done", done)
        o.setOptionalDate("Day", day)
        o.setOptionalTimeSpan("Start", start)
        o.setOptionalTimeSpan("End", end)
        o.setInt("Estimate", estimate)
        return o
    }

    init(id: String, progress: Int, done: Bool, day: Date?, start: Int?, end: Int?, estimate: Int) {
        self.id = id
        self.progress = progress
        self.done = done
        self.day = day
        self.start = start
        self.end = end
        self.estimate = estimate
    }

    init?(json o: JSONObject) {
        guard let id = o.str("Id") else { return nil }
        self.id = id
        progress = o.int("Progress") ?? 0
        done = o.bool("Done") ?? false
        day = o.date("Day")
        start = o.timeSpan("Start")
        end = o.timeSpan("End")
        estimate = o.int("Estimate") ?? 0
    }
}

/// Capture only fields that day closing can change. Never snapshot or replace
/// measured focus records, preferences, task IDs, names, or unrelated tasks.
public struct DayCloseTaskState: Equatable {
    public var id: String
    public var kind: String
    public var archived: Bool
    public var percent: Int
    public var done: Bool
    public var completed: Date?
    public var plannedDate: Date?
    /// nil = default(DateTime).
    public var start: Date?
    public var deadline: Date
    public var estimate: Int
    public var steps: [DayCloseStepState]
    /// Raw DailyStudyGoal objects of the closed day.
    public var goals: [JSONObject]
    /// Raw PostponementEvent objects (whole history).
    public var postponements: [JSONObject]
    /// False when a nested list was null/missing in a stored checkpoint.
    var listsPresent = true

    public static func capture(_ task: TaskItem, _ day: Date) -> DayCloseTaskState {
        let d = day.startOfDay
        let steps = task.steps.sorted { $0.id < $1.id }.map { s in
            DayCloseStepState(id: s.id, progress: s.progressPercent, done: s.done, day: s.plannedDate, start: s.plannedStart, end: s.plannedEnd, estimate: s.estimatedMinutes)
        }
        let goals = task.raw.objects("DailyGoals").filter { DailyStudyGoal(raw: $0).day.startOfDay == d }
        return DayCloseTaskState(id: task.id, kind: task.effectiveKind, archived: task.archived, percent: task.progressPercent,
                                 done: task.isCompleted, completed: task.completedAt, plannedDate: task.plannedDate,
                                 start: task.startTime, deadline: task.deadline, estimate: task.estimatedMinutes,
                                 steps: steps, goals: goals, postponements: task.raw.objects("Postponements"))
    }

    var json: JSONObject {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setStr("Kind", kind)
        o.setBool("Archived", archived)
        o.setInt("Percent", percent)
        o.setBool("Done", done)
        o.setOptionalDate("Completed", completed)
        o.setOptionalDate("PlannedDate", plannedDate)
        o.setRequiredDate("Start", start)
        o.setRequiredDate("Deadline", deadline)
        o.setInt("Estimate", estimate)
        o.setObjects("Steps", steps.map(\.json))
        o.setObjects("Goals", goals)
        o.setObjects("Postponements", postponements)
        return o
    }

    init(id: String, kind: String, archived: Bool, percent: Int, done: Bool, completed: Date?, plannedDate: Date?, start: Date?, deadline: Date, estimate: Int, steps: [DayCloseStepState], goals: [JSONObject], postponements: [JSONObject]) {
        self.id = id
        self.kind = kind
        self.archived = archived
        self.percent = percent
        self.done = done
        self.completed = completed
        self.plannedDate = plannedDate
        self.start = start
        self.deadline = deadline
        self.estimate = estimate
        self.steps = steps
        self.goals = goals
        self.postponements = postponements
    }

    init?(json o: JSONObject) {
        guard let id = o.str("Id") else { return nil }
        self.id = id
        kind = o.str("Kind") ?? ""
        archived = o.bool("Archived") ?? false
        percent = o.int("Percent") ?? 0
        done = o.bool("Done") ?? false
        completed = o.date("Completed")
        plannedDate = o.date("PlannedDate")
        start = o.date("Start")
        deadline = o.date("Deadline") ?? .distantPast
        estimate = o.int("Estimate") ?? 0
        let stepValues = o["Steps"]?.arrayValue
        let goalValues = o["Goals"]?.arrayValue
        let postValues = o["Postponements"]?.arrayValue
        listsPresent = stepValues != nil && goalValues != nil && postValues != nil
        steps = (stepValues ?? []).compactMap { $0.objectValue }.compactMap { DayCloseStepState(json: $0) }
        goals = (goalValues ?? []).compactMap { $0.objectValue }
        postponements = (postValues ?? []).compactMap { $0.objectValue }
    }

    /// Same: compares the serialized form, like the Windows JSON comparison.
    public func same(_ other: DayCloseTaskState) -> Bool {
        JSONWriter.data(.object(json)) == JSONWriter.data(.object(other.json))
    }

    /// Restores the captured fields on `task` for `day`.
    public func apply(_ task: inout TaskItem, _ day: Date) {
        task.progressPercent = percent
        task.isCompleted = done
        task.completedAt = completed
        task.plannedDate = plannedDate
        if task.startTime != start || task.deadline != deadline {
            task.alertStage = 0
        }
        task.startTime = start
        task.deadline = deadline
        task.estimatedMinutes = estimate
        var list = task.steps
        for old in steps {
            guard let i = list.firstIndex(where: { $0.id == old.id }) else { continue }
            list[i].progressPercent = old.progress
            list[i].done = old.done
            list[i].plannedDate = old.day
            list[i].plannedStart = old.start
            list[i].plannedEnd = old.end
            list[i].estimatedMinutes = old.estimate
        }
        task.steps = list
        let d = day.startOfDay
        var allGoals = task.raw.objects("DailyGoals").filter { DailyStudyGoal(raw: $0).day.startOfDay != d }
        allGoals.append(contentsOf: goals)
        task.raw.setObjects("DailyGoals", allGoals)
        task.raw.setObjects("Postponements", postponements)
    }
}

/// Closing = 0, Closed = 1, Undoing = 2 (stored as numbers, like System.Text.Json).
public enum DayClosePhase: Int, Equatable {
    case closing = 0
    case closed = 1
    case undoing = 2
}

public struct DayClosePatch: Equatable {
    public var before: DayCloseTaskState
    public var after: DayCloseTaskState

    public init(before: DayCloseTaskState, after: DayCloseTaskState) {
        self.before = before
        self.after = after
    }
}

/// Cross-file transaction record for 오늘 공부 마감 and 결산 취소.
public struct DayCloseCheckpoint: Equatable {
    public var day: Date
    public var previousEnded: Date?
    public var result: FocusDayResult
    public var phase: DayClosePhase
    /// Older reports may have no ClosedAt or pre-close snapshot.
    public var reportOnly: Bool
    public var patches: [DayClosePatch]
    var phaseValid = true
    var patchesValid = true

    public init(day: Date, previousEnded: Date?, result: FocusDayResult, phase: DayClosePhase, reportOnly: Bool = false, patches: [DayClosePatch]) {
        self.day = day.startOfDay
        self.previousEnded = previousEnded
        self.result = result
        self.phase = phase
        self.reportOnly = reportOnly
        self.patches = patches
    }

    public init?(json o: JSONObject) {
        guard let day = o.date("Day"), let resultObject = o["Result"]?.objectValue else { return nil }
        self.day = day
        previousEnded = o.date("PreviousEnded")
        result = FocusDayResult(raw: resultObject)
        let phaseNumber = o.int("Phase") ?? -1
        if let p = DayClosePhase(rawValue: phaseNumber) {
            phase = p
        } else {
            phase = .closed
            phaseValid = false
        }
        reportOnly = o.bool("ReportOnly") ?? false
        var list: [DayClosePatch] = []
        guard let values = o["Patches"]?.arrayValue else {
            patches = []
            patchesValid = false
            return
        }
        for v in values {
            guard let p = v.objectValue,
                  let b = p["Before"]?.objectValue.flatMap({ DayCloseTaskState(json: $0) }),
                  let a = p["After"]?.objectValue.flatMap({ DayCloseTaskState(json: $0) }) else {
                patchesValid = false
                continue
            }
            list.append(DayClosePatch(before: b, after: a))
        }
        patches = list
    }

    public var json: JSONObject {
        var o = JSONObject()
        o.setRequiredDate("Day", day)
        o.setOptionalDate("PreviousEnded", previousEnded)
        o["Result"] = .object(result.raw)
        o.setInt("Phase", phase.rawValue)
        o.setBool("ReportOnly", reportOnly)
        o.setObjects("Patches", patches.map { p in
            var x = JSONObject()
            x["Before"] = .object(p.before.json)
            x["After"] = .object(p.after.json)
            return x
        })
        return o
    }

    /// DayCloseCheckpoint.Valid.
    public var isValid: Bool {
        if !phaseValid || !patchesValid { return false }
        if result.day.startOfDay != day.startOfDay { return false }
        if result.closedAt == nil && !reportOnly { return false }
        for p in patches {
            if p.before.id.trimmingCharacters(in: .whitespaces).isEmpty || p.before.id != p.after.id { return false }
            if !p.before.listsPresent || !p.after.listsPresent { return false }
        }
        return Set(patches.map { $0.before.id }).count == patches.count
    }

    public static func diff(_ before: [DayCloseTaskState], _ after: [DayCloseTaskState]) -> [DayClosePatch] {
        var byId: [String: DayCloseTaskState] = [:]
        for s in after { byId[s.id] = s }
        var result: [DayClosePatch] = []
        for b in before {
            guard let a = byId[b.id] else { continue }
            if !b.same(a) {
                result.append(DayClosePatch(before: b, after: a))
            }
        }
        return result
    }

    public static func hasUniqueIds(_ tasks: [TaskItem]) -> Bool {
        if Set(tasks.map(\.id)).count != tasks.count { return false }
        for t in tasks {
            let ids = t.steps.map(\.id)
            if Set(ids).count != ids.count { return false }
        }
        return true
    }

    /// Report-only cancellation: only the target day's closed flags change.
    public static func forReportCancellation(_ tasks: [TaskItem], _ result: FocusDayResult, _ previousEnded: Date?) -> DayCloseCheckpoint {
        let day = result.day.startOfDay
        let closed = tasks.map { DayCloseTaskState.capture($0, day) }
        var open = tasks.map { DayCloseTaskState.capture($0, day) }
        for i in open.indices {
            open[i].goals = open[i].goals.map { (g: JSONObject) -> JSONObject in
                var goal = g
                goal.setBool("Closed", false)
                return goal
            }
        }
        return DayCloseCheckpoint(day: day, previousEnded: previousEnded, result: result, phase: .undoing, reportOnly: true, patches: diff(open, closed))
    }

    public func matches(_ tasks: [TaskItem], after: Bool) -> Bool {
        for patch in patches {
            let state = after ? patch.after : patch.before
            let found = tasks.filter { $0.id == state.id }
            if found.count != 1 { return false }
            if !state.same(DayCloseTaskState.capture(found[0], day)) { return false }
        }
        return true
    }

    public func apply(_ tasks: inout [TaskItem], after: Bool) {
        for patch in patches {
            let state = after ? patch.after : patch.before
            guard let i = tasks.firstIndex(where: { $0.id == state.id }) else { continue }
            state.apply(&tasks[i], day)
        }
    }
}

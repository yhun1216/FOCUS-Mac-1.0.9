import Foundation

// MARK: - Raw field helpers

extension JSONObject {
    func str(_ key: String) -> String? {
        self[key]?.stringValue
    }

    func int(_ key: String) -> Int? {
        self[key]?.intValue
    }

    func double(_ key: String) -> Double? {
        self[key]?.doubleValue
    }

    func bool(_ key: String) -> Bool? {
        self[key]?.boolValue
    }

    func date(_ key: String) -> Date? {
        guard let s = str(key) else { return nil }
        return DotNetDate.parse(s)
    }

    func timeSpan(_ key: String) -> Int? {
        guard let s = str(key) else { return nil }
        return DotNetDate.parseTimeSpan(s)
    }

    mutating func setStr(_ key: String, _ v: String?) {
        self[key] = v.map { .string($0) } ?? .null
    }

    mutating func setInt(_ key: String, _ v: Int) {
        self[key] = .int(Int64(v))
    }

    mutating func setOptionalInt(_ key: String, _ v: Int?) {
        if let v {
            self[key] = .int(Int64(v))
        } else {
            self[key] = .null
        }
    }

    mutating func setDouble(_ key: String, _ v: Double) {
        self[key] = .double(v)
    }

    mutating func setOptionalDouble(_ key: String, _ v: Double?) {
        if let v {
            self[key] = .double(v)
        } else {
            self[key] = .null
        }
    }

    mutating func setBool(_ key: String, _ v: Bool) {
        self[key] = .bool(v)
    }

    mutating func setOptionalBool(_ key: String, _ v: Bool?) {
        if let v {
            self[key] = .bool(v)
        } else {
            self[key] = .null
        }
    }

    /// Non-nullable .NET DateTime: nil is written as 0001-01-01T00:00:00.
    mutating func setRequiredDate(_ key: String, _ v: Date?) {
        self[key] = .string(DotNetDate.format(v))
    }

    /// Nullable DateTime?: nil is written as JSON null.
    mutating func setOptionalDate(_ key: String, _ v: Date?) {
        self[key] = v.map { .string(DotNetDate.format($0)) } ?? .null
    }

    mutating func setOptionalTimeSpan(_ key: String, _ v: Int?) {
        self[key] = v.map { .string(DotNetDate.formatTimeSpan($0)) } ?? .null
    }

    func objects(_ key: String) -> [JSONObject] {
        (self[key]?.arrayValue ?? []).compactMap(\.objectValue)
    }

    mutating func setObjects(_ key: String, _ v: [JSONObject]) {
        self[key] = .array(v.map { .object($0) })
    }

    func strings(_ key: String) -> [String] {
        (self[key]?.arrayValue ?? []).compactMap(\.stringValue)
    }

    mutating func setStrings(_ key: String, _ v: [String]) {
        self[key] = .array(v.map { .string($0) })
    }
}

public func newId() -> String {
    UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
}

// MARK: - .NET numeric helpers

/// Math.Round(x) in .NET: banker's rounding (MidpointRounding.ToEven).
@inline(__always) func roundEven(_ x: Double) -> Int {
    Int(x.rounded(.toNearestOrEven))
}

/// Math.Round(x, MidpointRounding.AwayFromZero).
@inline(__always) func roundAway(_ x: Double) -> Int {
    Int(x.rounded(.toNearestOrAwayFromZero))
}

@inline(__always) func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int {
    min(hi, max(lo, v))
}

@inline(__always) func clampD(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
    min(hi, max(lo, v))
}

// MARK: - Kinds and priority (values are stored in JSON — never change them)

public enum TaskKinds {
    public static let exam = "시험"
    public static let assignment = "과제"
    public static let study = "해야 할 일"
    public static let project = "프로젝트"
    public static let life = "생활"

    public static let displayOrder = [study, life, assignment, exam, project]
    public static let all = [exam, assignment, study, project]
    public static let scheduleOrder = [study, assignment, exam, project]

    /// Windows TaskKinds.Display: the study kind is shown as "공부".
    public static func display(_ kind: String) -> String {
        kind == study ? "공부" : kind
    }

    public static func deadlineOnly(_ kind: String) -> Bool {
        kind == assignment || kind == project
    }

    public static func deadlineLabel(_ kind: String) -> String {
        kind == project ? "마감" : kind == assignment ? "제출" : "시험"
    }

    /// Theme section key (Windows TaskKinds.Section).
    public static func section(_ kind: String, manager: Bool = false) -> String {
        if kind == life { return "Card" }
        let prefix: String
        if kind == exam {
            prefix = "Exam"
        } else if kind == assignment {
            prefix = "Assignment"
        } else if kind == project {
            prefix = "Project"
        } else {
            prefix = "Study"
        }
        return prefix + (manager ? "ManagerSection" : "Section")
    }

    /// Theme ink key (Windows TaskKinds.Color).
    public static func color(_ kind: String) -> String {
        switch kind {
        case exam: return "ExamInk"
        case assignment: return "AssignmentInk"
        case project: return "ProjectInk"
        case life: return "Muted"
        default: return "StudyInk"
        }
    }

    /// Mac helper: exam, assignment or project.
    public static func isOfficial(_ kind: String) -> Bool {
        kind == exam || kind == assignment || kind == project
    }
}

public enum TaskPriority {
    public static let critical = "매우 중요"
    public static let legacyCritical = "존나 중요"
    public static let all = [critical, "높음", "보통", "낮음"]

    public static func rank(_ p: String?) -> Int {
        switch p {
        case critical, legacyCritical: return 3
        case "높음": return 2
        case "낮음": return 0
        default: return 1
        }
    }

    public static func display(_ p: String?) -> String {
        all[3 - rank(p)]
    }

    /// Theme ink key (Windows TaskPriority.Ink).
    public static func ink(_ p: String?) -> String {
        switch rank(p) {
        case 3: return "PriorityCritical"
        case 2: return "PriorityHigh"
        case 0: return "UrgencyGreen"
        default: return "RiskAmber"
        }
    }

    public static func important(_ p: String?) -> Bool {
        rank(p) >= 2
    }
}

// MARK: - TaskStep

public struct TaskStep: Identifiable, Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
        if (raw.str("Id") ?? "").isEmpty {
            self.raw.setStr("Id", newId())
        }
    }

    /// New step with every field the Windows model writes, in its order.
    public init(title: String, estimatedMinutes: Int = 0) {
        var o = JSONObject()
        o.setBool("ScheduleFixed", false)
        o.setStr("Id", newId())
        o.setInt("ProgressPercent", 0)
        o.setStr("Title", title)
        o.setBool("Done", false)
        o.setOptionalDate("PlannedDate", nil)
        o.setOptionalTimeSpan("PlannedStartTime", nil)
        o.setOptionalTimeSpan("PlannedEndTime", nil)
        o.setInt("EstimatedMinutes", estimatedMinutes)
        self.raw = o
    }

    public var id: String {
        get { raw.str("Id") ?? "" }
        set { raw.setStr("Id", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var done: Bool {
        get { raw.bool("Done") ?? false }
        set { raw.setBool("Done", newValue) }
    }

    public var scheduleFixed: Bool {
        get { raw.bool("ScheduleFixed") ?? false }
        set { raw.setBool("ScheduleFixed", newValue) }
    }

    /// Stored value (not clamped, like C#). Use `effectiveProgress` for display.
    public var progressPercent: Int {
        get { raw.int("ProgressPercent") ?? 0 }
        set { raw.setInt("ProgressPercent", newValue) }
    }

    public var plannedDate: Date? {
        get { raw.date("PlannedDate") }
        set { raw.setOptionalDate("PlannedDate", newValue) }
    }

    /// Seconds after midnight (TimeSpan).
    public var plannedStart: Int? {
        get { raw.timeSpan("PlannedStartTime") }
        set { raw.setOptionalTimeSpan("PlannedStartTime", newValue) }
    }

    public var plannedEnd: Int? {
        get { raw.timeSpan("PlannedEndTime") }
        set { raw.setOptionalTimeSpan("PlannedEndTime", newValue) }
    }

    public var estimatedMinutes: Int {
        get { raw.int("EstimatedMinutes") ?? 0 }
        set { raw.setInt("EstimatedMinutes", newValue) }
    }

    public var effectiveProgress: Int {
        done ? 100 : clamp(progressPercent, 0, 100)
    }

    public var effectiveEstimatedMinutes: Int {
        if estimatedMinutes > 0 { return estimatedMinutes }
        if let s = plannedStart, let e = plannedEnd, let m = StudyTime.duration(s, e) { return m }
        return 0
    }

    public var remainingMinutes: Int {
        TaskItem.remaining(effectiveEstimatedMinutes, effectiveProgress)
    }
}

// MARK: - Plan recovery audit (TaskItem.RecoveryMoves)

public struct PlanRecoveryEvent: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    public init(stepId: String?, recordedAt: Date, fromDay: Date, fromStart: Date?, fromEnd: Date?, toStart: Date, toEnd: Date, progress: Int, reason: String) {
        var o = JSONObject()
        o.setStr("StepId", stepId)
        o.setRequiredDate("RecordedAt", recordedAt)
        o.setRequiredDate("FromDay", fromDay)
        o.setOptionalDate("FromStart", fromStart)
        o.setOptionalDate("FromEnd", fromEnd)
        o.setRequiredDate("ToStart", toStart)
        o.setRequiredDate("ToEnd", toEnd)
        o.setInt("Progress", progress)
        o.setStr("Reason", reason)
        raw = o
    }

    public var stepId: String? { raw.str("StepId") }
    public var recordedAt: Date { raw.date("RecordedAt") ?? .distantPast }
    public var fromDay: Date { raw.date("FromDay") ?? .distantPast }
    public var fromStart: Date? { raw.date("FromStart") }
    public var fromEnd: Date? { raw.date("FromEnd") }
    public var toStart: Date { raw.date("ToStart") ?? .distantPast }
    public var toEnd: Date { raw.date("ToEnd") ?? .distantPast }
    public var progress: Int { raw.int("Progress") ?? 0 }
    public var reason: String { raw.str("Reason") ?? "" }
}

// MARK: - TaskItem

/// Countdown/battery state computed by Windows TaskItem.Refresh.
public struct TaskDisplayState: Equatable {
    public var dayText: String
    public var phaseText: String
    public var remainingText: String
    public var batteryLevel: Double
    /// Hex colour as Windows writes it (dark or light palette).
    public var batteryColor: String
    public var isOverdue: Bool
}

public struct TaskItem: Identifiable, Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    /// New item with every field the Windows model writes, in its order.
    public static func make(kind: String, title: String, now: Date = Date()) -> TaskItem {
        var o = JSONObject()
        o.setStr("Id", newId())
        o.setStr("Title", title)
        o.setOptionalDate("CreatedAt", now)
        o.setStr("TermId", nil)
        o.setStr("Category", "")
        o.setStr("Priority", "보통")
        o.setStr("Kind", kind)
        o.setBool("IsLife", false)
        o.setOptionalDate("ClassificationUpdatedAt", nil)
        o.setRequiredDate("StartTime", nil)
        o.setRequiredDate("Deadline", now)
        o.setBool("HasDeadline", TaskKinds.deadlineOnly(kind))
        o.setBool("IsCompleted", false)
        o.setBool("Notified", false)
        o.setInt("AlertStage", 0)
        o.setOptionalDate("CompletedAt", nil)
        o.setBool("Archived", false)
        o.setBool("RemovedFromSchedule", false)
        o.setBool("ScheduleFixed", false)
        o.setStr("Subject", "")
        o.setInt("EstimatedMinutes", 0)
        o.setInt("ProgressPercent", 0)
        o.setOptionalDate("PlannedDate", nil)
        o["DailyGoals"] = .array([])
        o["Postponements"] = .array([])
        o["RecoveryMoves"] = .array([])
        o.setBool("PostponementHistoryInitialized", true)
        o.setOptionalDate("GoalDeadline", nil)
        o.setOptionalDate("PreparationDate", nil)
        o["Steps"] = .array([])
        o.setInt("FocusSessions", 0)
        return TaskItem(raw: o)
    }

    public var id: String {
        get { raw.str("Id") ?? "" }
        set { raw.setStr("Id", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var createdAt: Date? {
        get { raw.date("CreatedAt") }
        set { raw.setOptionalDate("CreatedAt", newValue) }
    }

    public var termId: String? {
        get { raw.str("TermId") }
        set { raw.setStr("TermId", newValue) }
    }

    public var category: String {
        get { raw.str("Category") ?? "" }
        set { raw.setStr("Category", newValue) }
    }

    public var priority: String {
        get { raw.str("Priority") ?? "보통" }
        set { raw.setStr("Priority", newValue) }
    }

    public var kindRaw: String? {
        get { raw.str("Kind") }
        set { raw.setStr("Kind", newValue) }
    }

    /// Life (생활) flag for study-kind items. Callers set ClassificationUpdatedAt explicitly, like Windows.
    public var isLife: Bool {
        get { raw.bool("IsLife") ?? false }
        set { raw.setBool("IsLife", newValue) }
    }

    public var classificationUpdatedAt: Date? {
        get { raw.date("ClassificationUpdatedAt") }
        set { raw.setOptionalDate("ClassificationUpdatedAt", newValue) }
    }

    /// nil = .NET default(DateTime).
    public var startTime: Date? {
        get { raw.date("StartTime") }
        set { raw.setRequiredDate("StartTime", newValue) }
    }

    public var deadline: Date {
        get { raw.date("Deadline") ?? Date.distantPast }
        set { raw.setRequiredDate("Deadline", newValue) }
    }

    public var hasDeadline: Bool {
        get { raw.bool("HasDeadline") ?? false }
        set { raw.setBool("HasDeadline", newValue) }
    }

    public var isCompleted: Bool {
        get { raw.bool("IsCompleted") ?? false }
        set { raw.setBool("IsCompleted", newValue) }
    }

    public var notified: Bool {
        get { raw.bool("Notified") ?? false }
        set { raw.setBool("Notified", newValue) }
    }

    public var alertStage: Int {
        get { raw.int("AlertStage") ?? 0 }
        set { raw.setInt("AlertStage", newValue) }
    }

    public var completedAt: Date? {
        get { raw.date("CompletedAt") }
        set { raw.setOptionalDate("CompletedAt", newValue) }
    }

    public var archived: Bool {
        get { raw.bool("Archived") ?? false }
        set { raw.setBool("Archived", newValue) }
    }

    public var removedFromSchedule: Bool {
        get { raw.bool("RemovedFromSchedule") ?? false }
        set { raw.setBool("RemovedFromSchedule", newValue) }
    }

    public var scheduleFixed: Bool {
        get { raw.bool("ScheduleFixed") ?? false }
        set { raw.setBool("ScheduleFixed", newValue) }
    }

    public var subject: String {
        get { raw.str("Subject") ?? "" }
        set { raw.setStr("Subject", newValue) }
    }

    public var estimatedMinutes: Int {
        get { raw.int("EstimatedMinutes") ?? 0 }
        set { raw.setInt("EstimatedMinutes", newValue) }
    }

    /// Stored value (not clamped, like C#).
    public var progressPercent: Int {
        get { raw.int("ProgressPercent") ?? 0 }
        set { raw.setInt("ProgressPercent", newValue) }
    }

    public var plannedDate: Date? {
        get { raw.date("PlannedDate") }
        set { raw.setOptionalDate("PlannedDate", newValue) }
    }

    public var dailyGoals: [DailyStudyGoal] {
        get { raw.objects("DailyGoals").map(DailyStudyGoal.init(raw:)) }
        set { raw.setObjects("DailyGoals", newValue.map(\.raw)) }
    }

    public var postponements: [PostponementEvent] {
        get { raw.objects("Postponements").map(PostponementEvent.init(raw:)) }
        set { raw.setObjects("Postponements", newValue.map(\.raw)) }
    }

    public var recoveryMoves: [PlanRecoveryEvent] {
        get { raw.objects("RecoveryMoves").map(PlanRecoveryEvent.init(raw:)) }
        set { raw.setObjects("RecoveryMoves", newValue.map(\.raw)) }
    }

    public var postponementHistoryInitialized: Bool {
        get { raw.bool("PostponementHistoryInitialized") ?? false }
        set { raw.setBool("PostponementHistoryInitialized", newValue) }
    }

    public var goalDeadline: Date? {
        get { raw.date("GoalDeadline") }
        set { raw.setOptionalDate("GoalDeadline", newValue) }
    }

    public var preparationDate: Date? {
        get { raw.date("PreparationDate") }
        set { raw.setOptionalDate("PreparationDate", newValue) }
    }

    public var steps: [TaskStep] {
        get { raw.objects("Steps").map(TaskStep.init(raw:)) }
        set { raw.setObjects("Steps", newValue.map(\.raw)) }
    }

    public var focusSessions: Int {
        get { raw.int("FocusSessions") ?? 0 }
        set { raw.setInt("FocusSessions", newValue) }
    }

    public var hasDailyGoals: Bool {
        !(raw["DailyGoals"]?.arrayValue ?? []).isEmpty
    }

    public func step(_ id: String?) -> TaskStep? {
        guard let id else { return nil }
        return steps.first { $0.id == id }
    }

    /// Replaces one step (by id). Returns false when the step is missing.
    @discardableResult
    public mutating func updateStep(_ id: String, _ change: (inout TaskStep) -> Void) -> Bool {
        var list = steps
        guard let i = list.firstIndex(where: { $0.id == id }) else { return false }
        change(&list[i])
        steps = list
        return true
    }

    // MARK: Derived (mirrors TaskItem.cs)

    public var effectiveKind: String {
        if let k = kindRaw, TaskKinds.all.contains(k) { return k }
        if category == TaskKinds.project { return TaskKinds.project }
        if hasDeadline || category == TaskKinds.assignment { return TaskKinds.assignment }
        if category == TaskKinds.exam { return TaskKinds.exam }
        return TaskKinds.study
    }

    public var countsAsStudy: Bool {
        effectiveKind != TaskKinds.study || !isLife
    }

    public var displayKind: String {
        countsAsStudy ? effectiveKind : TaskKinds.life
    }

    /// TaskItem.RemainingFor: ceil(minutes × (100 − percent) / 100).
    public static func remaining(_ minutes: Int, _ percent: Int) -> Int {
        let p = clamp(percent, 0, 100)
        return Int((Double(max(0, minutes)) * Double(100 - p) / 100).rounded(.up))
    }

    public var totalEstimatedMinutes: Int {
        let s = steps
        if s.isEmpty || s.allSatisfy({ $0.effectiveEstimatedMinutes <= 0 }) {
            return max(0, StudyTime.effectiveEstimate(self))
        }
        return s.reduce(0) { $0 + $1.effectiveEstimatedMinutes }
    }

    public var overallProgress: Int {
        if isCompleted { return 100 }
        let s = steps
        if s.isEmpty { return clamp(progressPercent, 0, 100) }
        if s.allSatisfy({ $0.effectiveProgress == 100 }) { return 100 }
        var weight = 0.0
        var sum = 0.0
        for step in s {
            let w = Double(max(1, step.effectiveEstimatedMinutes))
            weight += w
            sum += w * Double(step.effectiveProgress)
        }
        return min(99, roundEven(sum / weight))
    }

    public var remainingEstimatedMinutes: Int {
        if isCompleted { return 0 }
        let s = steps
        if s.isEmpty || s.allSatisfy({ $0.effectiveEstimatedMinutes <= 0 }) {
            return TaskItem.remaining(StudyTime.effectiveEstimate(self), overallProgress)
        }
        return s.reduce(0) { $0 + $1.remainingMinutes }
    }

    public var stepText: String {
        let s = steps
        if s.isEmpty { return "" }
        return "\(s.filter { $0.effectiveProgress == 100 }.count)/\(s.count) 완료"
    }

    /// "목표 MM.dd HH:mm" or "".
    public var goalText: String {
        guard let g = goalDeadline else { return "" }
        return "목표 " + Fmt.monthDayTime.string(from: g)
    }

    /// "공식 MM.dd HH:mm".
    public var officialText: String {
        "공식 " + Fmt.monthDayTime.string(from: deadline)
    }

    /// "제출 MM.dd HH:mm" for deadline-only kinds, otherwise "시작 …\n종료 …".
    public var scheduleText: String {
        let kind = effectiveKind
        if TaskKinds.deadlineOnly(kind) {
            return TaskKinds.deadlineLabel(kind) + " " + Fmt.monthDayTime.string(from: deadline)
        }
        let start = startTime.map { Fmt.monthDayTime.string(from: $0) } ?? "01.01 00:00"
        return "시작 " + start + "\n종료 " + Fmt.monthDayTime.string(from: deadline)
    }

    /// TaskItem.SetCompletionState.
    public mutating func setCompletionState(_ done: Bool, now: Date) {
        isCompleted = done
        // Reopen direct study that was marked 100%; retain the preparation
        // percentages of an official exam or submission.
        if !done && effectiveKind == TaskKinds.study && steps.isEmpty && progressPercent >= 100 {
            progressPercent = 0
        }
        completedAt = done ? now : nil
    }

    /// Legacy Mac name for `setCompletionState`.
    public mutating func setCompletion(_ done: Bool, now: Date = Date()) {
        setCompletionState(done, now: now)
    }

    public func isToday(_ now: Date) -> Bool {
        let day = now.startOfDay
        if plannedDate?.startOfDay == day { return true }
        if steps.contains(where: { $0.plannedDate?.startOfDay == day }) { return true }
        if deadline.startOfDay == day { return true }
        if let goal = goalDeadline, goal.startOfDay == day { return true }
        if let start = startTime, start.startOfDay <= day && deadline.startOfDay >= day { return true }
        if let prep = preparationDate, prep.startOfDay <= day && deadline.startOfDay >= day { return true }
        if !isCompleted {
            if deadline < now { return true }
            if let passed = goalDeadline, passed < now { return true }
        }
        return false
    }

    /// Countdown target (TaskItem.Target).
    public func target(_ now: Date) -> Date {
        let kind = effectiveKind
        if TaskKinds.deadlineOnly(kind), let goal = goalDeadline, goal < deadline, now < goal {
            return goal
        }
        if !TaskKinds.deadlineOnly(kind), let start = startTime, now < start, now < deadline {
            return start
        }
        return deadline
    }

    public func isOverdue(_ now: Date) -> Bool {
        !isCompleted && deadline <= now
    }

    /// Mac helper: visible in the active schedule (not archived or removed).
    public var isActive: Bool {
        !archived && !removedFromSchedule
    }

    // MARK: Refresh (countdown + battery)

    public static func urgencyColorKey(_ days: Double) -> String {
        days <= 2 ? "UrgencyRed" : days <= 7 ? "UrgencyOrange" : days <= 15 ? "UrgencyGreen" : "UrgencyBlue"
    }

    private static func urgencyBrush(_ days: Double, _ light: Bool) -> String {
        if days <= 2 { return light ? "#B85F66" : "#FF6679" }
        if days <= 7 { return light ? "#C4772C" : "#FFAD60" }
        if days <= 15 { return light ? "#4F875F" : "#57D69A" }
        return light ? "#387FBD" : "#70B8FF"
    }

    /// "N일 HH시간" / "N시간 MM분" / "MM분 SS초" (TaskItem.Format).
    public static func formatSpan(_ seconds: Double) -> String {
        let s = max(0, seconds)
        let total = Int(s)
        if s >= 86400 {
            return "\(Int(s / 86400))일 " + String(format: "%02d시간", (total % 86400) / 3600)
        }
        if s >= 3600 {
            return "\(Int(s / 3600))시간 " + String(format: "%02d분", (total % 3600) / 60)
        }
        return String(format: "%02d분 %02d초", (total % 3600) / 60, total % 60)
    }

    /// Port of TaskItem.Refresh. `startWaitMinutes` = Preferences.StartWaitMinutes.
    public func displayState(_ now: Date, startWaitMinutes: Int = 180, lightPalette: Bool = false) -> TaskDisplayState {
        let kind = effectiveKind
        let target = self.target(now)
        let waiting = !TaskKinds.deadlineOnly(kind) && startTime != nil && target == startTime && now < target
        let label = TaskKinds.deadlineLabel(kind)
        var phase: String
        if TaskKinds.deadlineOnly(kind) {
            if let g = goalDeadline, target == g {
                phase = "목표까지"
            } else if let g = goalDeadline, g <= now, now < deadline {
                phase = "목표 지남 · " + label + "까지"
            } else {
                phase = label + "까지"
            }
        } else if waiting {
            phase = kind == TaskKinds.exam ? "시험 시작까지" : "시작까지"
        } else {
            phase = "종료까지"
        }
        let remaining = target.timeIntervalSince(now)
        let overdue = !isCompleted && deadline <= now
        let denominator: Double
        if kind != TaskKinds.study {
            denominator = 30 * 86400
        } else if waiting {
            denominator = Double(startWaitMinutes) * 60
        } else {
            let start = startTime ?? Date(timeIntervalSince1970: -62135596800)
            denominator = max(1, deadline.timeIntervalSince(start))
        }
        let level = isCompleted || overdue ? 0 : clampD(remaining / denominator, 0, 1)
        let color: String
        if isCompleted {
            color = "#658C85"
        } else if kind == TaskKinds.study && waiting {
            if level > 0.5 {
                color = lightPalette ? "#4F875F" : "#57D69A"
            } else if level > 0.2 {
                color = lightPalette ? "#946200" : "#EAC55B"
            } else {
                color = lightPalette ? "#B85F66" : "#FF6679"
            }
        } else {
            color = TaskItem.urgencyBrush(remaining / 86400, lightPalette)
        }
        let text: String
        if isCompleted {
            text = "완료"
        } else if overdue {
            text = TaskItem.formatSpan(now.timeIntervalSince(deadline)) + " 지남"
        } else {
            text = TaskItem.formatSpan(remaining)
        }
        if isCompleted {
            phase = "완료"
        } else if overdue {
            phase = "기한 초과"
        }
        let days = now.daysUntil(target)
        let dayText = isCompleted ? "완료" : overdue ? "기한 초과" : days == 0 ? "D-Day" : "D-\(days)"
        return TaskDisplayState(dayText: dayText, phaseText: phase, remainingText: text, batteryLevel: level, batteryColor: color, isOverdue: overdue)
    }
}

// MARK: - Focus record

public struct FocusRecord: Identifiable, Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    public init(id: String = newId(), taskId: String?, stepId: String?, start: Date, end: Date, title: String, subject: String, manual: Bool) {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setStr("TaskId", taskId)
        o.setStr("StepId", stepId)
        o.setRequiredDate("Start", start)
        o.setRequiredDate("End", end)
        o.setStr("Title", title)
        o.setStr("Subject", subject)
        o.setBool("Manual", manual)
        raw = o
    }

    public var id: String {
        get { raw.str("Id") ?? "" }
        set { raw.setStr("Id", newValue) }
    }

    public var taskId: String? {
        get { raw.str("TaskId") }
        set { raw.setStr("TaskId", newValue) }
    }

    public var stepId: String? {
        get { raw.str("StepId") }
        set { raw.setStr("StepId", newValue) }
    }

    public var start: Date {
        get { raw.date("Start") ?? .distantPast }
        set { raw.setRequiredDate("Start", newValue) }
    }

    public var end: Date {
        get { raw.date("End") ?? .distantPast }
        set { raw.setRequiredDate("End", newValue) }
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    public var subject: String {
        get { raw.str("Subject") ?? "" }
        set { raw.setStr("Subject", newValue) }
    }

    public var manual: Bool {
        get { raw.bool("Manual") ?? false }
        set { raw.setBool("Manual", newValue) }
    }

    /// Whole minutes of the interval (display helper).
    public var minutes: Int {
        max(0, Int(end.timeIntervalSince(start) / 60))
    }
}

// MARK: - Unavailable block (공부 불가 시간)

public struct UnavailableBlock: Identifiable, Equatable {
    public var raw: JSONObject

    public var id: String {
        "\(title)-\(startMinute)-\(endMinute)-\(days)-\(date?.timeIntervalSince1970 ?? 0)-\(throughDate?.timeIntervalSince1970 ?? 0)"
    }

    public init(raw: JSONObject) {
        self.raw = raw
    }

    /// Weekly block (Date == nil). `days`: 0 = Sunday … 6 = Saturday.
    public init(title: String, days: [Int], startMinute: Int, endMinute: Int) {
        var o = JSONObject()
        o.setStr("Title", title)
        o.setOptionalDate("Date", nil)
        o.setOptionalDate("ThroughDate", nil)
        o["Days"] = .array(days.map { .int(Int64($0)) })
        o["BedtimeOverrides"] = .object(JSONObject())
        o.setInt("StartMinute", startMinute)
        o.setInt("EndMinute", endMinute)
        raw = o
    }

    /// Dated block ("특정 날짜"), optionally through an inclusive end date.
    public init(title: String, date: Date, through: Date? = nil, startMinute: Int, endMinute: Int) {
        self.init(title: title, days: [], startMinute: startMinute, endMinute: endMinute)
        raw.setOptionalDate("Date", date.startOfDay)
        raw.setOptionalDate("ThroughDate", through?.startOfDay)
    }

    public var title: String {
        get { raw.str("Title") ?? "" }
        set { raw.setStr("Title", newValue) }
    }

    /// nil = repeating weekly restriction.
    public var date: Date? {
        get { raw.date("Date") }
        set { raw.setOptionalDate("Date", newValue) }
    }

    /// Inclusive range end for all-day events.
    public var throughDate: Date? {
        get { raw.date("ThroughDate") }
        set { raw.setOptionalDate("ThroughDate", newValue) }
    }

    /// 0 = Sunday … 6 = Saturday (System.DayOfWeek). Accepts numbers or enum names.
    public var days: [Int] {
        get {
            let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
            return (raw["Days"]?.arrayValue ?? []).compactMap { v in
                if let i = v.intValue, (0...6).contains(i) { return i }
                if let s = v.stringValue?.lowercased() { return names.firstIndex(of: s) }
                return nil
            }
        }
        set { raw["Days"] = .array(newValue.map { .int(Int64($0)) }) }
    }

    /// Key: original calendar start date "yyyy-MM-dd". Value: shifted bedtime.
    public var bedtimeOverrides: [String: Date] {
        get {
            var d: [String: Date] = [:]
            for p in raw["BedtimeOverrides"]?.objectValue?.pairs ?? [] {
                if let s = p.value.stringValue, let date = DotNetDate.parse(s) {
                    d[p.key] = date
                }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .string(DotNetDate.format($0.value))) }
            raw["BedtimeOverrides"] = .object(JSONObject(pairs))
        }
    }

    public var startMinute: Int {
        get { raw.int("StartMinute") ?? 0 }
        set { raw.setInt("StartMinute", newValue) }
    }

    public var endMinute: Int {
        get { raw.int("EndMinute") ?? 0 }
        set { raw.setInt("EndMinute", newValue) }
    }

    /// UnavailableBlock.Valid.
    public var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && startMinute >= 0 && startMinute < 1440
            && endMinute >= 0 && endMinute <= 1440 && startMinute != endMinute
            && (date != nil || !days.isEmpty)
    }

    public func matches(_ day: Date) -> Bool {
        if let d = date {
            let through = throughDate ?? d
            return d.startOfDay <= day.startOfDay && day.startOfDay <= through.startOfDay
        }
        return days.contains(day.dotNetWeekday)
    }
}

// MARK: - Monitor placement (kept raw; widget geometry is a phase-2 concern)

public struct MonitorPlacement: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    public init(x: Double, y: Double, width: Double, height: Double, custom: Bool, anchored: Bool) {
        var o = JSONObject()
        o.setDouble("X", x)
        o.setDouble("Y", y)
        o.setDouble("Width", width)
        o.setDouble("Height", height)
        o.setBool("Custom", custom)
        o.setBool("Anchored", anchored)
        raw = o
    }

    public var x: Double { raw.double("X") ?? 0 }
    public var y: Double { raw.double("Y") ?? 0 }
    public var width: Double { raw.double("Width") ?? 680 }
    public var height: Double { raw.double("Height") ?? 210 }
    public var custom: Bool { raw.bool("Custom") ?? false }
    public var anchored: Bool { raw.bool("Anchored") ?? false }
}

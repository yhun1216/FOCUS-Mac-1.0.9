import Foundation

/// StudyTimeEdit: validated clock pair (seconds after midnight) and its minutes.
public struct StudyTimeEdit: Equatable {
    public var start: Int?
    public var end: Int?
    public var minutes: Int

    public init(start: Int?, end: Int?, minutes: Int) {
        self.start = start
        self.end = end
        self.minutes = minutes
    }
}

/// StudySlice: the part of a plan that falls on one (study or calendar) day.
public struct StudySlice: Equatable {
    public var day: Date
    public var minutes: Int
    public var startAt: Date?
    public var endAt: Date?

    public init(day: Date, minutes: Int, startAt: Date?, endAt: Date?) {
        self.day = day
        self.minutes = minutes
        self.startAt = startAt
        self.endAt = endAt
    }
}

/// Port of StudyTime.cs. Calendar dates use midnight; study accounting and the
/// today/tomorrow lists use a 06:00 study-day boundary. Never mix the two.
/// Clock times (TimeSpan) are seconds after midnight.
public enum StudyTime {
    public static let fullDay = 86400

    /// TryDuration: minutes between two clock times, crossing midnight if needed.
    public static func duration(_ start: Int, _ end: Int) -> Int? {
        guard start >= 0, start < fullDay, end >= 0, end < fullDay, end != start else { return nil }
        var d = end - start
        if d < 0 { d += fullDay }
        return Int((Double(d) / 60).rounded(.up))
    }

    static func validSlot(_ start: Int?, _ end: Int?) -> (Int, Int)? {
        guard let start, let end, duration(start, end) != nil else { return nil }
        return (start, end)
    }

    /// A valid time interval is authoritative for the allocated slot.
    public static func slotMinutes(_ task: TaskItem, _ step: TaskStep? = nil) -> Int {
        let (s0, e0) = times(task, step)
        guard let s = s0, let e = e0, let m = duration(s, e) else { return 0 }
        return m
    }

    public static func effectiveEstimate(_ task: TaskItem, _ step: TaskStep? = nil) -> Int {
        if let step { return step.effectiveEstimatedMinutes }
        return task.estimatedMinutes > 0 ? task.estimatedMinutes : slotMinutes(task)
    }

    public static func repairMissingEstimates(_ task: inout TaskItem) {
        if task.estimatedMinutes <= 0 && task.effectiveKind == TaskKinds.study {
            task.estimatedMinutes = slotMinutes(task)
        }
        var steps = task.steps
        var changed = false
        for i in steps.indices where steps[i].estimatedMinutes <= 0 {
            steps[i].estimatedMinutes = steps[i].effectiveEstimatedMinutes
            changed = true
        }
        if changed {
            task.steps = steps
        }
    }

    public static func slotLabel(_ task: TaskItem, _ step: TaskStep? = nil) -> String {
        let m = slotMinutes(task, step)
        return m > 0 ? WorkloadPlan.duration(m) : "시간 미정"
    }

    public static func isOvernight(_ start: Int?, _ end: Int?) -> Bool {
        guard case let (s, e)? = validSlot(start, end) else { return false }
        return e < s
    }

    /// day.Date + end, plus one day when the slot crosses midnight.
    public static func endAt(_ day: Date, _ start: Int, _ end: Int) -> Date {
        let base = day.startOfDay.adding(seconds: end)
        return end < start ? base.addingDays(1) : base
    }

    /// The 06:00 study day an actual moment belongs to.
    public static func studyDay(_ actual: Date) -> Date {
        actual.addingTimeInterval(-6 * 3600).startOfDay
    }

    public static func dayStart(_ day: Date) -> Date {
        day.startOfDay.addingTimeInterval(6 * 3600)
    }

    public static func startStudyDay(_ day: Date, _ start: Int?, _ end: Int?) -> Date {
        if case let (s, _)? = validSlot(start, end) {
            return studyDay(day.startOfDay.adding(seconds: s))
        }
        return day.startOfDay
    }

    public static func reportDay(_ day: Date, _ start: Int?, _ end: Int?) -> Date {
        if case let (s, e)? = validSlot(start, end) {
            return studyDay(endAt(day, s, e).addingTimeInterval(-0.001))
        }
        return day.startOfDay
    }

    public static func reportDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date) -> Date {
        let t = times(task, step)
        return reportDay(anchor, t.0, t.1)
    }

    public static func coversDay(_ anchor: Date, _ start: Int?, _ end: Int?, _ day: Date) -> Bool {
        let d = day.startOfDay
        return startStudyDay(anchor, start, end) <= d && reportDay(anchor, start, end) >= d
    }

    public static func coversDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date) -> Bool {
        let t = times(task, step)
        return coversDay(anchor, t.0, t.1, day)
    }

    /// (start, end) clock times for a task or step.
    public static func times(_ task: TaskItem, _ step: TaskStep?) -> (Int?, Int?) {
        if let step {
            return (step.plannedStart, step.plannedEnd)
        }
        if task.effectiveKind == TaskKinds.study, let start = task.startTime {
            return (Int(start.timeOfDaySeconds), Int(task.deadline.timeOfDaySeconds))
        }
        return (nil, nil)
    }

    /// Explicit calendar date selections use midnight; today views and study accounting use 06:00.
    public static func calendarCoversDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date) -> Bool {
        let (s0, e0) = times(task, step)
        guard case let (s, e)? = validSlot(s0, e0) else {
            return anchor.startOfDay == day.startOfDay
        }
        let a = anchor.startOfDay.adding(seconds: s)
        let z = endAt(anchor, s, e)
        return a < day.startOfDay.addingDays(1) && z > day.startOfDay
    }

    public static func displayDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ now: Date) -> Date {
        calendarCoversDay(task, step, anchor, now.startOfDay) ? now.startOfDay : anchor.startOfDay
    }

    public static func inProgress(_ day: Date, _ start: Int?, _ end: Int?, _ now: Date) -> Bool {
        guard case let (s, e)? = validSlot(start, end) else { return false }
        return now >= day.startOfDay.adding(seconds: s) && now < endAt(day, s, e)
    }

    public static func isPast(_ task: TaskItem, _ step: TaskStep?, _ day: Date, _ now: Date) -> Bool {
        let (s0, e0) = times(task, step)
        if case let (s, e)? = validSlot(s0, e0) {
            return endAt(day, s, e) <= now
        }
        return day.startOfDay < now.startOfDay
    }

    /// TryClock: "HH:mm" (or "HH:mm:ss" when allowed) → seconds after midnight.
    public static func tryClock(_ input: String, allowSeconds: Bool = false) -> Int? {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if parts.count != 2 && !(allowSeconds && parts.count == 3) { return nil }
        guard let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, h <= 23, m >= 0, m <= 59 else { return nil }
        var sec = 0
        if parts.count == 3 {
            guard let s = Int(parts[2]), s >= 0, s <= 59 else { return nil }
            sec = s
        }
        return h * 3600 + m * 60 + sec
    }

    /// Legacy name.
    public static func parseClock(_ text: String) -> Int? {
        tryClock(text)
    }

    /// TryEdit: optional (both empty) or a valid start/end pair.
    public static func tryEdit(start: String, end: String, fallback: Int, optional: Bool) -> StudyTimeEdit? {
        if optional && start.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && end.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return StudyTimeEdit(start: nil, end: nil, minutes: fallback)
        }
        guard let a = tryClock(start), let b = tryClock(end), let minutes = duration(a, b) else { return nil }
        return StudyTimeEdit(start: a, end: b, minutes: minutes)
    }

    /// "hh:mm" or "".
    public static func clock(_ time: Int?) -> String {
        guard let time else { return "" }
        let t = ((time % fullDay) + fullDay) % fullDay
        return String(format: "%02d:%02d", t / 3600, (t % 3600) / 60)
    }

    /// "HH:mm–HH:mm" with "다음 날 " before an end on the next day.
    public static func range(_ start: Int?, _ end: Int?) -> String {
        guard let start, let end else { return "" }
        return clock(start) + "–" + (isOvernight(start, end) ? "다음 날 " : "") + clock(end)
    }

    public static func endHint(_ edit: StudyTimeEdit) -> String {
        isOvernight(edit.start, edit.end) ? " · 다음 날 종료" : ""
    }

    /// Study days run from 06:00 through 05:59:59 the next morning.
    /// Split only at a study-day boundary, retaining real times for overlap tests.
    public static func allocate(_ day: Date, _ start: Int?, _ end: Int?, _ estimated: Int, _ remaining: Int) -> [StudySlice] {
        allocateCore(day, start, end, estimated, remaining, calendar: false)
    }

    public static func allocateCalendar(_ day: Date, _ start: Int?, _ end: Int?, _ estimated: Int, _ remaining: Int) -> [StudySlice] {
        allocateCore(day, start, end, estimated, remaining, calendar: true)
    }

    private static func allocateCore(_ dayIn: Date, _ start: Int?, _ end: Int?, _ estimatedIn: Int, _ remainingIn: Int, calendar: Bool) -> [StudySlice] {
        let day = dayIn.startOfDay
        let estimated = max(0, estimatedIn)
        let remaining = clamp(remainingIn, 0, estimated)
        guard case let (s, e)? = validSlot(start, end) else {
            return [StudySlice(day: day, minutes: remaining, startAt: nil, endAt: nil)]
        }
        let actualStart = day.adding(seconds: s)
        let actualEnd = endAt(day, s, e)
        let firstDay = calendar ? actualStart.startOfDay : studyDay(actualStart)
        let boundary = calendar ? firstDay.addingDays(1) : dayStart(firstDay.addingDays(1))
        if actualEnd <= boundary {
            return [StudySlice(day: firstDay, minutes: remaining, startAt: actualStart, endAt: actualEnd)]
        }
        let ratio = boundary.timeIntervalSince(actualStart) / actualEnd.timeIntervalSince(actualStart)
        let first = clamp(Int((Double(estimated) * ratio).rounded(.up)), 0, estimated)
        let leftFirst = max(0, first - (estimated - remaining))
        return [
            StudySlice(day: firstDay, minutes: leftFirst, startAt: actualStart, endAt: boundary),
            StudySlice(day: firstDay.addingDays(1), minutes: remaining - leftFirst, startAt: boundary, endAt: actualEnd)
        ]
    }

    /// True when the slot on `day` overlaps any unavailable block.
    public static func conflicts(_ blocks: [UnavailableBlock], _ day: Date, _ start: Int?, _ end: Int?) -> Bool {
        guard case let (s, e)? = validSlot(start, end) else { return false }
        let a = day.startOfDay.adding(seconds: s)
        let z = endAt(day, s, e)
        var date = a.startOfDay
        while date <= z.startOfDay {
            for b in StudyAvailability.slices(blocks, date) {
                if date.addingMinutes(b.start) < z && date.addingMinutes(b.end) > a {
                    return true
                }
            }
            date = date.addingDays(1)
        }
        return false
    }

    /// "D-3", "D-Day", "D+2" by calendar date (midnight).
    public static func dday(_ day: Date, _ now: Date) -> String {
        let d = now.daysUntil(day)
        return d == 0 ? "D-Day" : d > 0 ? "D-\(d)" : "D+\(abs(d))"
    }

    public static func ddayColor(_ day: Date, _ now: Date) -> String {
        day.startOfDay <= now.startOfDay ? "ErrorInk" : "Muted"
    }

    /// Moves a timed study task to another day, keeping (or replacing) its clock times.
    public static func moveStudy(_ task: inout TaskItem, _ day: Date, _ edit: StudyTimeEdit? = nil) {
        if task.effectiveKind != TaskKinds.study { return }
        if task.startTime == nil && edit == nil { return }
        let currentStart = task.startTime.map { Int($0.timeOfDaySeconds) } ?? 0
        let currentEnd = Int(task.deadline.timeOfDaySeconds)
        let s = edit?.start ?? currentStart
        let e = edit?.end ?? currentEnd
        guard duration(s, e) != nil else { return }
        task.startTime = day.startOfDay.adding(seconds: s)
        task.deadline = endAt(day, s, e)
        if let edit {
            task.estimatedMinutes = edit.minutes
        }
    }
}

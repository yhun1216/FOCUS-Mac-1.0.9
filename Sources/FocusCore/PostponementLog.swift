import Foundation

/// Kept separately from daily completion snapshots: moving again, completing
/// later, or reopening the day's report must not erase/double-count it.
public struct PostponementEvent: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    public init(stepId: String?, title: String, recordedAt: Date, from: Date, to: Date, percent: Int, reason: String = "", imported: Bool = false, manual: Bool? = nil, studyFromDay: Date? = nil, studyRecordedDay: Date? = nil) {
        var o = JSONObject()
        o.setStr("StepId", stepId)
        o.setStr("Title", title)
        o.setRequiredDate("RecordedAt", recordedAt)
        o.setRequiredDate("From", from)
        o.setRequiredDate("To", to)
        o.setInt("Percent", percent)
        o.setStr("Reason", reason)
        o.setBool("Imported", imported)
        o.setOptionalBool("Manual", manual)
        o.setOptionalDate("StudyFromDay", studyFromDay)
        o.setOptionalDate("StudyRecordedDay", studyRecordedDay)
        raw = o
    }

    public var stepId: String? { raw.str("StepId") }
    public var title: String { raw.str("Title") ?? "" }
    public var recordedAt: Date { raw.date("RecordedAt") ?? .distantPast }
    public var from: Date { raw.date("From") ?? .distantPast }
    public var to: Date { raw.date("To") ?? .distantPast }
    public var percent: Int { raw.int("Percent") ?? 0 }
    public var reason: String { raw.str("Reason") ?? "" }
    public var imported: Bool { raw.bool("Imported") ?? false }
    public var manual: Bool? { raw.bool("Manual") }
    public var studyFromDay: Date? { raw.date("StudyFromDay") }
    public var studyRecordedDay: Date? { raw.date("StudyRecordedDay") }
}

public enum PostponementLog {
    /// Imports older moves that retained both dates in the day ledger (lower bound).
    public static func initialize(_ task: inout TaskItem) {
        if task.postponementHistoryInitialized { return }
        var events = task.postponements
        for goal in task.dailyGoals {
            guard goal.moved, goal.current < 100, let movedTo = goal.movedTo, movedTo.startOfDay > goal.day.startOfDay else { continue }
            let day = goal.day.startOfDay
            if events.contains(where: { $0.stepId == goal.stepId && $0.from.startOfDay == day && $0.recordedAt.startOfDay == day }) {
                continue
            }
            events.append(PostponementEvent(stepId: goal.stepId, title: goal.title, recordedAt: day, from: day, to: movedTo.startOfDay, percent: goal.current, imported: true))
        }
        task.postponements = events
        task.postponementHistoryInitialized = true
    }

    /// A missed scheduled day pushed later counts. Proactive changes to a future
    /// plan, same-day time edits, and moving earlier are not failures.
    @discardableResult
    public static func record(_ task: inout TaskItem, _ step: TaskStep?, _ fromIn: Date, _ toIn: Date, _ percent: Int, _ now: Date, reason: String = "", manual: Bool = true) -> Bool {
        let from = fromIn.startOfDay
        let to = toIn.startOfDay
        let slot = StudyTime.times(task, step)
        let fromDay = StudyTime.startStudyDay(from, slot.0, slot.1)
        let today = StudyTime.studyDay(now)
        if task.isCompleted || task.archived || percent >= 100 || from > now.startOfDay || to <= from || to < now.startOfDay {
            return false
        }
        let title = step == nil ? task.title : task.title + " · " + (step?.title ?? "")
        var events = task.postponements
        events.append(PostponementEvent(stepId: step?.id, title: title, recordedAt: now, from: from, to: to, percent: clamp(percent, 0, 100), reason: reason.trimmingCharacters(in: .whitespacesAndNewlines), manual: manual, studyFromDay: fromDay, studyRecordedDay: today))
        task.postponements = events
        return true
    }

    public static func eventDay(_ e: PostponementEvent) -> Date {
        e.studyRecordedDay?.startOfDay ?? e.recordedAt.startOfDay
    }

    /// Legacy records have no explicit source flag: exclude known automated moves.
    public static func isManual(_ e: PostponementEvent) -> Bool {
        if let manual = e.manual { return manual }
        if e.imported { return false }
        let reason = e.reason
        return !reason.hasPrefix("일정 복구") && reason != "일정 추천 적용" && reason != "일정 일괄 편집" && reason != "예약 또는 불가 시간 충돌"
    }

    /// Monday of the week containing `day`.
    public static func weekStart(_ day: Date) -> Date {
        let d = day.startOfDay
        return d.addingDays(-((d.dotNetWeekday + 6) % 7))
    }

    public static func weeklyManualCount(_ tasks: [TaskItem], _ day: Date) -> Int {
        let start = weekStart(day)
        let end = day.startOfDay
        var count = 0
        for t in tasks {
            for e in t.postponements where isManual(e) {
                let d = eventDay(e)
                if d >= start && d <= end { count += 1 }
            }
        }
        return count
    }

    public static func weeklyComment(_ count: Int, _ day: Date) -> String {
        let comments: [String]
        if count == 0 {
            comments = ["이번 주 계획을 꾸준히 지키고 있네요!", "미룬 일이 없어요. 좋은 흐름을 이어가세요.", "이번 주 계획대로 차근차근 진행하고 있어요."]
        } else if count <= 2 {
            comments = ["대체로 계획을 잘 지키고 있어요.", "남은 일정도 무리 없이 이어가세요.", "조금 늦어져도 다음 계획부터 다시 시작하면 돼요."]
        } else if count <= 5 {
            comments = ["하루 공부 분량이 적절한지 점검해 보세요.", "남은 분량을 작은 단계로 나눠보세요.", "중요한 일부터 순서를 다시 정해보세요."]
        } else {
            comments = ["계획을 조금 더 현실적으로 조정해 보는 건 어떨까요?", "하루에 할 수 있는 양부터 계획해 보세요.", "시간을 넉넉히 잡고 우선순위 높은 일부터 시작하세요."]
        }
        let index = ((day.dayOfYear + count) % comments.count + comments.count) % comments.count
        return comments[index]
    }

    /// Manual postponements of one task/step.
    public static func count(_ task: TaskItem, _ stepId: String?) -> Int {
        task.postponements.filter { isManual($0) && $0.stepId == stepId }.count
    }

    public static func total(_ task: TaskItem) -> Int {
        task.postponements.filter(isManual).count
    }

    public static func rawCount(_ task: TaskItem) -> Int {
        task.postponements.count
    }

    /// "{n}번 미룸!" or "".
    public static func badge(_ count: Int) -> String {
        count > 0 ? "\(count)번 미룸!" : ""
    }

    public static func rollback(_ task: inout TaskItem, _ count: Int) {
        var events = task.postponements
        if events.count > count {
            events.removeSubrange(count..<events.count)
            task.postponements = events
        }
    }
}

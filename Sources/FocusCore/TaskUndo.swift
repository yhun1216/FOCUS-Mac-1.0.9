import Foundation

/// Session-local, bounded undo (20 entries). Only schedule data is restored;
/// timer counters and unrelated rows are never replaced by an old snapshot.
/// Labels used by the app: 진행률 변경, 일정 추가, 일정 수정, 일정 삭제, 완료 변경,
/// 세부계획 완료 변경, 일정 일괄 편집, 일정 자동 배치, 일정 이동, 보관 항목 복원,
/// 완료항목 정리, 공부시간 수정.
public final class TaskUndo {
    struct Patch {
        var id: String
        var before: TaskItem?
        var after: TaskItem?
    }

    struct Entry {
        var day: Date
        var label: String
        var patches: [Patch]
    }

    private var entries: [Entry] = []

    public init() {}

    public static func copy(_ t: TaskItem) -> TaskItem { t }

    public static func capture(_ tasks: [TaskItem]) -> [TaskItem] { tasks }

    /// Comparison key ignoring FocusSessions, AlertStage and Notified.
    static func key(_ t: TaskItem) -> Data {
        var c = t
        c.focusSessions = 0
        c.alertStage = 0
        c.notified = false
        return JSONWriter.data(.object(c.raw))
    }

    public var count: Int { entries.count }

    public func push(before: [TaskItem], after: [TaskItem], day: Date, label: String) {
        if !DayCloseCheckpoint.hasUniqueIds(before) || !DayCloseCheckpoint.hasUniqueIds(after) {
            clear()
            return
        }
        var a: [String: TaskItem] = [:]
        for t in before { a[t.id] = t }
        var b: [String: TaskItem] = [:]
        for t in after { b[t.id] = t }
        var ids: [String] = before.map(\.id)
        for t in after where a[t.id] == nil {
            ids.append(t.id)
        }
        var patches: [Patch] = []
        for id in ids {
            let old = a[id]
            let current = b[id]
            if let old, let current, TaskUndo.key(old) == TaskUndo.key(current) { continue }
            patches.append(Patch(id: id, before: old, after: current))
        }
        if patches.isEmpty { return }
        entries.append(Entry(day: day.startOfDay, label: label, patches: patches))
        if entries.count > 20 { entries.removeFirst() }
    }

    /// Label of the newest entry if it belongs to `day`.
    public func label(_ day: Date) -> String? {
        guard let e = entries.last, e.day == day.startOfDay else { return nil }
        return e.label
    }

    public func clear() {
        entries.removeAll()
    }

    static func apply(_ tasks: inout [TaskItem], _ e: Entry, reverse: Bool) {
        for p in e.patches {
            let target = reverse ? p.before : p.after
            let found = tasks.firstIndex { $0.id == p.id }
            guard let state = target else {
                if let found { tasks.remove(at: found) }
                continue
            }
            guard let index = found else {
                tasks.append(state)
                continue
            }
            // Preserve independent focus counts.
            var restored = state
            restored.focusSessions = tasks[index].focusSessions
            tasks[index] = restored
        }
    }

    /// Undoes the newest entry of `day`. `save` persists `tasks` and returns success.
    public func tryUndo(_ tasks: inout [TaskItem], day: Date, focusId: String?, save: ([TaskItem]) -> Bool) -> (ok: Bool, message: String) {
        guard let e = entries.last, e.day == day.startOfDay else {
            return (false, "실행 취소할 변경이 없습니다.")
        }
        for p in e.patches {
            let current = tasks.first { $0.id == p.id }
            if (current == nil) != (p.after == nil) {
                return (false, "이후 일정이 변경되어 안전하게 되돌릴 수 없습니다.")
            }
            if let current, let after = p.after, TaskUndo.key(current) != TaskUndo.key(after) {
                return (false, "이후 일정이 변경되어 안전하게 되돌릴 수 없습니다.")
            }
            if p.before == nil, let current, current.focusSessions > 0 {
                return (false, "집중 기록이 있는 새 일정은 삭제 대신 일정 정리를 사용하세요.")
            }
            if p.id == focusId {
                return (false, "해당 일정의 집중 세션을 먼저 종료하세요.")
            }
        }
        let original = tasks
        var working = tasks
        TaskUndo.apply(&working, e, reverse: true)
        if !save(working) {
            tasks = original
            return (false, "저장 실패로 실행 취소하지 못했습니다.")
        }
        tasks = working
        entries.removeLast()
        return (true, e.label + " 실행 취소 완료")
    }
}

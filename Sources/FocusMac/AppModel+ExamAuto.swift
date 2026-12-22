import Foundation
import FocusCore

extension AppModel {
    func autoCompleteExams(_ current: Date) {
        guard canPlanChanges, !prefs.dayResults.contains(where: { $0.day.startOfDay == StudyTime.studyDay(current) }) else { return }
        let ids = Set(activeTasks.filter { $0.examCanAutoComplete(current) }.map(\.id))
        guard !ids.isEmpty else { return }
        // Mark before capturing the undo baseline, retaining the handled flag on undo.
        let original = tasks
        for i in tasks.indices where ids.contains(tasks[i].id) { tasks[i].examAutoDone = true }
        let result = commitTasks(label: "시험 응시 완료 (자동)") { list in
            for i in list.indices where ids.contains(list[i].id) {
                let end = list[i].deadline
                list[i].setCompletionState(true, now: end)
            }
            StudyJournal.observe(&list, current)
        }
        if !result.ok { tasks = original } else { notify("시험이 끝나 응시 완료로 표시했어요. 실행 취소로 되돌릴 수 있어요.") }
    }
}

extension AppModel {
    func tickNight(_ current: Date) {
        var records = prefs.allNighters
        guard let i = records.lastIndex(where: { !$0.notified && $0.bedtime <= current && $0.bedtime > current.addingHours(-6) }) else { return }
        let old = prefs
        records[i].notified = true
        prefs.allNighters = records
        if savePrefsQuietly() != nil { prefs = old; return }
        if focusActive { pauseFocus() }
        notify("설정한 취침 시각이에요. 공부를 마치고 쉬어 보세요.")
    }
}

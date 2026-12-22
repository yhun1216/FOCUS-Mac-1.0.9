import SwiftUI
import AppKit
import FocusCore

// First-run setup and compatibility entry points used by the phase-1 views.
// New UI should call the Windows-named actions in AppModel+*.swift directly.
extension AppModel {
    // MARK: First run (초기 설정 / FOCUS 시작하기)

    struct OnboardingAnswers {
        var dailyGoalMinutes = 360
        var focusMinutes = 25
        var breakMinutes = 5
        var bedtime = 24 * 60
        var wakeUp = 7 * 60
        var addSleep = true
        var subjects: [String] = []
        var classBlocks: [UnavailableBlock] = []
        /// Kept for the old onboarding view; Windows has no planning window setting.
        var planStartMinute = 9 * 60
        var planEndMinute = 23 * 60
        var timetableStartMinute = 360
        var askActualDuration = false
        var coachEnabled = true
    }

    /// Windows onboarding saves DailyGoalMinutes, TimetableStartMinute, AskActualDuration,
    /// CoachEnabled and OnboardingDone. The Mac form also adds sleep/class blocks and
    /// registers subjects (as alias name → name, like "과목 및 별칭" with an empty alias).
    func completeOnboarding(_ a: OnboardingAnswers) {
        prefs.dailyGoalMinutes = a.dailyGoalMinutes
        prefs.focusMinutes = a.focusMinutes
        prefs.breakMinutes = a.breakMinutes
        prefs.timetableStartMinute = a.timetableStartMinute
        prefs.askActualDuration = a.askActualDuration
        prefs.coachEnabled = a.coachEnabled
        var blocks: [UnavailableBlock] = []
        if a.addSleep && a.bedtime % 1440 != a.wakeUp {
            blocks.append(UnavailableBlock(title: "수면", days: Array(0...6), startMinute: a.bedtime % 1440, endMinute: a.wakeUp))
        }
        blocks += a.classBlocks.filter(\.isValid)
        let existing = prefs.unavailableBlocks
        for b in blocks {
            let duplicate = existing.contains { e in
                e.title == b.title && e.days == b.days && e.startMinute == b.startMinute && e.endMinute == b.endMinute
            }
            if !duplicate {
                prefs.appendBlock(b)
            }
        }
        var aliases = prefs.subjectAliases
        for s in a.subjects {
            let name = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && aliases[name] == nil { aliases[name] = name }
        }
        prefs.subjectAliases = aliases
        prefs.onboardingDone = true
        savePrefs()
        showOnboarding = false
        coachModeChanged()
    }

    /// "나중에".
    func skipOnboarding() {
        prefs.onboardingDone = true
        savePrefs()
        showOnboarding = false
    }

    /// Tutorial progress (TutorialStep / TutorialDone).
    func setTutorialStep(_ step: Int, done: Bool = false) {
        prefs.tutorialStep = step
        if done { prefs.tutorialDone = true }
        savePrefs()
    }

    /// Deletes all data after a full backup and shows the first-run setup again.
    func resetAllData() {
        if focus != nil { stopFocus() }
        if let err = store.resetAll() {
            banner = err
            return
        }
        reload()
        banner = "모든 데이터를 지웠습니다. 이전 데이터는 데이터 폴더의 full-backups에 보관되어 있습니다."
        page = .today
        showOnboarding = true
    }

    // MARK: Editor entry points

    /// Opens the editor with a new draft (일정 추가 defaults: today now+15 min…+1 h 15 min, otherwise 09:00–10:00).
    func newTask(kind: String, day: Date? = nil) {
        let isLife = kind == TaskKinds.life
        let storedKind = isLife ? TaskKinds.study : kind
        var t = TaskItem.make(kind: storedKind, title: "")
        t.category = storedKind
        t.isLife = isLife
        let current = Date()
        let base = (day ?? current).startOfDay
        var start: Date
        if base == current.startOfDay {
            start = current.addingMinutes(15)
            start = Date(timeIntervalSince1970: (start.timeIntervalSince1970 / 60).rounded(.down) * 60)
        } else {
            start = base.addingHours(9)
        }
        let end = start.addingMinutes(60)
        if TaskKinds.deadlineOnly(storedKind) {
            t.deadline = end
        } else {
            t.startTime = start
            t.deadline = end
        }
        if storedKind == TaskKinds.study {
            t.plannedDate = start.startOfDay
            t.estimatedMinutes = 60
        }
        editing = EditRequest(task: t, isNew: true)
    }

    func edit(_ id: String) {
        if let t = task(id) {
            editing = EditRequest(task: t, isNew: false)
        }
    }

    // MARK: Compatibility (phase-1 views)

    /// Saves an edited task through the Windows details flow (confirmations via `prompt`).
    func upsert(_ draft: TaskItem) {
        let isNew = task(draft.id) == nil
        run { options in self.saveTaskDetails(draft, isNew: isNew, options: options) }
    }

    /// Generic field change of one task ("일정 수정" undo label).
    func update(_ id: String, _ change: (inout TaskItem) -> Void) {
        guard let current = task(id) else { return }
        var draft = current
        change(&draft)
        if draft == current { return }
        let r = commitTaskDetails(draft, isNew: false, previous: current)
        if !r.ok || !r.message.isEmpty { notify(r.message) }
    }

    func delete(_ id: String) {
        let r = deleteTask(id)
        if !r.succeeded { notify(r.message) }
    }

    func archiveCompleted() {
        _ = clearCompleted()
    }

    /// Check button of a legacy plan row.
    func toggle(_ row: PlanRow) {
        if let step = row.step {
            run { options in self.setStepCompleted(row.task.id, step.id, !row.isDone, options: options) }
        } else {
            run { options in self.setCompleted(row.task.id, !row.isDone, options: options) }
        }
    }

    func setStep(_ taskId: String, _ stepId: String, done: Bool) {
        run { options in self.setStepCompleted(taskId, stepId, done, options: options) }
    }

    /// Suggestion for the editor's estimate hint, from measured durations (AcademicAssistant.Learn).
    func estimateRatio(_ subject: String?) -> (ratio: Double, samples: Int)? {
        let learned = AcademicAssistant.learn(tasks, StudyTime.studyDay(Date()))
        if let subject, let hit = learned.first(where: { $0.subject.caseInsensitiveCompare(subject) == .orderedSame }) {
            return (hit.ratio, hit.records)
        }
        guard !learned.isEmpty else { return nil }
        let expected = learned.reduce(0) { $0 + $1.expected }
        let actual = learned.reduce(0) { $0 + $1.actual }
        guard expected > 0 else { return nil }
        return (Double(actual) / Double(expected), learned.reduce(0) { $0 + $1.records })
    }
}

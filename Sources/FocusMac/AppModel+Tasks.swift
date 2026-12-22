import SwiftUI
import FocusCore

// Task edits, completion, progress and actual-duration entry
// (MainWindow.TaskEdit.cs, MainWindow.Progress.cs, parts of ScheduleChanges.cs).
extension AppModel {
    // MARK: Actual duration (AskDuration / RecordDurations)

    /// Windows AskDuration without the dialog: nil when no new progress is credited.
    func durationRequest(_ task: TaskItem, _ step: TaskStep?, next: Int, previousOverride: Int? = nil, estimateOverride: Int? = nil) -> DurationRequest? {
        if !task.countsAsStudy { return nil }
        let previous = previousOverride ?? step?.effectiveProgress ?? (task.effectiveKind == TaskKinds.study ? task.overallProgress : task.progressPercent)
        let day = todayStudyDay
        let goals = task.dailyGoals
        let goal = goals.first { $0.day.startOfDay == day && $0.stepId == step?.id }
        let prior = goals.filter { $0.day.startOfDay < day && $0.stepId == step?.id }.map { $0.creditCurrent ?? $0.current }.max() ?? 0
        let baseline = max(previous, goal?.creditBaseline ?? prior)
        if next <= baseline || goal?.closed == true { return nil }
        let estimateBase = goal?.creditEstimate ?? estimateOverride ?? step?.effectiveEstimatedMinutes ?? StudyTime.effectiveEstimate(task)
        let estimate = StudyJournal.creditDelta(estimateBase, baseline, next)
        let title = step == nil ? task.title : task.title + " · " + (step?.title ?? "")
        return DurationRequest(taskId: task.id, stepId: step?.id, previous: baseline, next: next, minutes: nil, title: title, estimate: estimate)
    }

    /// Fills minutes from the options, or asks (when 실제 소요시간 입력 is on).
    func resolveDurations(_ requests: [DurationRequest], _ options: ActionOptions) -> (requests: [DurationRequest]?, prompt: ActionResult?) {
        if !prefs.askActualDuration || requests.isEmpty {
            return (requests, nil)
        }
        guard let answers = options.durations else {
            let questions = requests.map { DurationQuestion(id: $0.key, title: $0.title, estimate: $0.estimate) }
            return (nil, .needsDurations(questions))
        }
        var filled = requests
        for i in filled.indices {
            if let minutes = answers[filled[i].key], minutes >= 0, minutes <= 100000 {
                filled[i].minutes = minutes
            }
        }
        return (filled, nil)
    }

    static func recordDurations(_ requests: [DurationRequest], in tasks: inout [TaskItem], now: Date) {
        let day = StudyTime.studyDay(now)
        for request in requests {
            guard let minutes = request.minutes, let ti = tasks.firstIndex(where: { $0.id == request.taskId }) else { continue }
            var goals = tasks[ti].dailyGoals
            guard let gi = goals.firstIndex(where: { $0.day.startOfDay == day && $0.stepId == request.stepId }) else { continue }
            StudyDuration.record(&goals[gi], request.previous, minutes)
            tasks[ti].dailyGoals = goals
        }
    }

    /// CaptureToday: observe with credit capture (not saved by itself).
    func captureToday() {
        var copy = tasks
        StudyJournal.observe(&copy, Date(), captureCredit: true)
        tasks = copy
    }

    // MARK: Conflict and draft confirmations

    /// New overlaps compared with the current active schedule (MainWindow.ScheduleWarnings).
    func scheduleWarnings(_ proposed: [TaskItem], blocks: [UnavailableBlock]? = nil) -> [ScheduleConflicts.Conflict] {
        let liveKey = focus?.taskId.map { ScheduleConflicts.key($0, focus?.stepId) }
        let newBlocks = blocks.map { prefs.withEvents($0) } ?? prefs.effectiveBlocks
        return ScheduleConflicts.newConflicts(activeTasks, proposed, prefs.effectiveBlocks, newBlocks, now: Date(), liveEnd: focusReservedUntil, liveKey: liveKey)
    }

    /// ConfirmScheduleWarnings → nil to proceed, otherwise a confirmation request.
    func confirmScheduleWarnings(_ proposed: [TaskItem], blocks: [UnavailableBlock]? = nil, options: ActionOptions, cancelMessage: String) -> ActionResult? {
        let conflicts = scheduleWarnings(proposed, blocks: blocks)
        if conflicts.isEmpty || options.confirmed.contains(.conflicts) { return nil }
        let request = ConfirmationRequest(kind: .conflicts, title: "일정 시간이 겹칩니다", message: "겹치는 시간 \(conflicts.count)건",
                                          conflicts: conflicts, cancelMessage: cancelMessage)
        return .needsConfirmation(request)
    }

    private struct FocusSlotState: Equatable {
        var start: Date?
        var deadline: Date
        var day: Date?
        var stepStart: Int?
        var stepEnd: Int?
    }

    private func focusSlot(_ task: TaskItem) -> FocusSlotState {
        let step = task.step(focus?.stepId)
        return FocusSlotState(start: task.startTime, deadline: task.deadline, day: step?.plannedDate ?? task.plannedDate, stepStart: step?.plannedStart, stepEnd: step?.plannedEnd)
    }

    /// ConfirmDraft: focus lock, fixed-slot confirmation, conflict warning.
    func confirmDraft(_ draft: TaskItem, isNew: Bool, options: ActionOptions, cancelMessage: String = "일정 변경을 취소했습니다.") -> ActionResult? {
        let original = activeTasks.first { $0.id == draft.id }
        if !isNew, let original, original.id == focusLockedTaskId {
            let changed = focusSlot(original) != focusSlot(draft) || (focus?.stepId != nil && draft.step(focus?.stepId) == nil)
            if changed { return .failed("집중 세션을 종료한 뒤 해당 시간을 수정하세요.") }
        }
        if let original {
            let oldSlots = ScheduleConflicts.slots([original], includeCompleted: true).filter { $0.fixed && !$0.official && !$0.completed }
            var newSlots: [String: CalendarSlot] = [:]
            for s in ScheduleConflicts.slots([draft], includeCompleted: true) where newSlots[s.key] == nil {
                newSlots[s.key] = s
            }
            let moved = oldSlots.filter { s in
                guard let target = newSlots[s.key] else { return true }
                return target.start != s.start || target.end != s.end
            }
            if !moved.isEmpty && !options.confirmed.contains(.fixedSlot) {
                return .needsConfirmation(ConfirmationRequest(kind: .fixedSlot, title: "고정 일정 변경", message: "고정된 공부 시간도 직접 변경합니다. 계속할까요?", cancelMessage: cancelMessage))
            }
        }
        let proposed = activeTasks.filter { $0.id != draft.id } + [draft]
        return confirmScheduleWarnings(proposed, options: options, cancelMessage: cancelMessage)
    }

    // MARK: Add / edit / delete

    /// CommitTaskDetails: stores `task` (new or replacing `previous`), observes, records durations.
    func commitTaskDetails(_ taskIn: TaskItem, isNew: Bool, previous: TaskItem?, durations: [DurationRequest]? = nil) -> (ok: Bool, message: String) {
        var task = taskIn
        let now = Date()
        var undoBefore = tasks
        if !isNew, let previous {
            undoBefore.removeAll { $0.id == task.id }
            undoBefore.append(previous)
        }
        if isNew {
            if task.createdAt == nil { task.createdAt = now }
            if task.termId == nil {
                task.termId = AcademicProfile.period(prefs, now)?.id ?? prefs.activeTermId
            }
            PostponementLog.initialize(&task)
        }
        if isNew || previous?.isLife != task.isLife {
            task.classificationUpdatedAt = now
        }
        var working = tasks
        if let i = working.firstIndex(where: { $0.id == task.id }) {
            working[i] = task
        } else {
            working.append(task)
        }
        // Observe only this task with credit capture.
        if let i = working.firstIndex(where: { $0.id == task.id }) {
            var single = [working[i]]
            StudyJournal.observe(&single, now, captureCredit: true)
            working[i] = single[0]
        }
        if let durations {
            for request in durations {
                // New steps entered with progress are explicit user actions.
                let existedBefore = previous?.steps.contains { $0.id == request.stepId } ?? false
                guard !existedBefore, let stepId = request.stepId, let ti = working.firstIndex(where: { $0.id == task.id }) else { continue }
                var goals = working[ti].dailyGoals
                if let gi = goals.firstIndex(where: { $0.day.startOfDay == StudyTime.studyDay(now) && $0.stepId == stepId }), !goals[gi].closed {
                    goals[gi].creditBaseline = request.previous
                    if !goals[gi].creditOnly && goals[gi].sliceWholeEstimate == nil {
                        goals[gi].baseline = request.previous
                    }
                    working[ti].dailyGoals = goals
                }
            }
            AppModel.recordDurations(durations, in: &working, now: now)
        }
        let result = store.saveTasksResult(working)
        if !result.committed {
            return (false, result.message ?? "일정 저장 실패")
        }
        tasks = working
        undoStack.push(before: undoBefore, after: working, day: todayStudyDay, label: isNew ? "일정 추가" : "일정 수정")
        updateUndo()
        return (true, result.message ?? "")
    }

    /// 일정 추가 (§3.9) 등록: ConfirmDraft + CommitTaskDetails.
    func addTask(_ draft: TaskItem, options: ActionOptions = ActionOptions()) -> ActionResult {
        if let blocked = confirmDraft(draft, isNew: true, options: options, cancelMessage: "일정 변경을 취소했습니다.") {
            return blocked
        }
        let r = commitTaskDetails(draft, isNew: true, previous: nil)
        return r.ok ? .done(r.message) : .failed(r.message)
    }

    /// 할 일 상세 설정 / 수정 (§3.7) save. `draft` holds the edited fields; ledger,
    /// postponement and recovery history are taken from the stored task.
    func saveTaskDetails(_ draft: TaskItem, isNew: Bool, options: ActionOptions = ActionOptions()) -> ActionResult {
        if let blocked = confirmDraft(draft, isNew: isNew, options: options) {
            return blocked
        }
        let stored = isNew ? nil : task(draft.id)
        var requests: [DurationRequest] = []
        let original = stored ?? draft
        for edited in draft.steps {
            let originalStep = stored?.step(edited.id)
            let prior = originalStep?.effectiveProgress ?? 0
            if edited.effectiveProgress != prior && progressLockMessage != nil {
                return .failed("오늘 결산을 먼저 취소하세요.")
            }
            if edited.effectiveProgress > prior,
               let request = durationRequest(original, originalStep ?? edited, next: edited.effectiveProgress, previousOverride: prior, estimateOverride: originalStep?.effectiveEstimatedMinutes ?? edited.effectiveEstimatedMinutes) {
                requests.append(request)
            }
        }
        let resolved = resolveDurations(requests, options)
        if let prompt = resolved.prompt { return prompt }
        let durations = resolved.requests ?? []
        let studyOnly = draft.effectiveKind == TaskKinds.study
        if isNew {
            let r = commitTaskDetails(draft, isNew: true, previous: nil, durations: durations)
            return r.ok ? .done(r.message) : .failed(r.message)
        }
        guard stored != nil else { return .failed("이미 완료되었거나 변경된 일정입니다.") }
        captureToday()
        guard let previous = task(draft.id) else { return .failed("이미 완료되었거나 변경된 일정입니다.") }
        var t = previous
        let now = Date()
        let originalDay = WorkloadPlan.defaultDay(t)
        let previousSteps = t.steps
        for edited in draft.steps {
            if let originalStep = previousSteps.first(where: { $0.id == edited.id }), let newDay = edited.plannedDate,
               originalStep.plannedDate?.startOfDay != newDay.startOfDay {
                PostponementLog.record(&t, edited, originalStep.plannedDate ?? originalDay, newDay, edited.effectiveProgress, now)
            }
        }
        // For an ordinary study, changing its original schedule is also a plan change.
        if t.effectiveKind == TaskKinds.study && previousSteps.isEmpty && draft.steps.isEmpty {
            PostponementLog.record(&t, nil, originalDay, draft.startTime ?? draft.deadline, t.overallProgress, now)
        }
        if draft.deadline != t.deadline { t.alertStage = 0 }
        t.scheduleFixed = studyOnly && draft.scheduleFixed
        t.isLife = studyOnly && draft.isLife
        t.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        t.updateNotes(draft.notes)
        t.subject = t.isLife ? "" : draft.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        t.priority = draft.priority
        t.estimatedMinutes = draft.estimatedMinutes
        t.preparationDate = draft.preparationDate
        t.goalDeadline = draft.goalDeadline
        t.deadline = draft.deadline
        t.startTime = draft.startTime
        let keep = Set(draft.steps.map(\.id))
        var goals = t.dailyGoals
        let today = StudyTime.studyDay(now)
        for i in goals.indices {
            if let sid = goals[i].stepId, !goals[i].closed, goals[i].day.startOfDay == today, !keep.contains(sid) {
                goals[i].creditOnly = true
            }
        }
        t.dailyGoals = goals
        t.steps = draft.steps
        if studyOnly { t.plannedDate = draft.plannedDate?.startOfDay }
        let r = commitTaskDetails(t, isNew: false, previous: previous, durations: durations)
        return r.ok ? .done(r.message) : .failed(r.message)
    }

    /// DeleteTask: removes the schedule, keeps earned study time ("일정 삭제").
    @discardableResult
    func deleteTask(_ id: String) -> ActionResult {
        if id == focusLockedTaskId { return .failed("집중 세션을 먼저 종료하세요.") }
        let today = todayStudyDay
        let r = commitTasks(label: "일정 삭제") { list in
            guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            list[i].archived = true
            list[i].removedFromSchedule = true
            var goals = list[i].dailyGoals
            for g in goals.indices where !goals[g].closed && goals[g].day.startOfDay == today {
                goals[g].creditOnly = true
            }
            list[i].dailyGoals = goals
        }
        return r.ok ? .done(r.message ?? "") : .failed(r.message ?? "저장 실패")
    }

    /// RestoreArchived: un-archives a completed archived item ("보관 항목 복원").
    @discardableResult
    func restoreArchived(_ id: String) -> ActionResult {
        guard let t = task(id), ScheduleArchive.isArchived(t) else { return .failed("") }
        let r = commitTasks(label: "보관 항목 복원") { list in
            if let i = list.firstIndex(where: { $0.id == id }) { list[i].archived = false }
        }
        return r.ok ? .done(r.message ?? "") : .failed(r.message ?? "저장 실패")
    }

    /// ClearCompleted: archives completed items except the focus-locked one ("완료항목 정리").
    @discardableResult
    func clearCompleted() -> ActionResult {
        let locked = focusLockedTaskId
        let ids = activeTasks.filter { $0.isCompleted && $0.id != locked }.map(\.id)
        if ids.isEmpty { return .done("") }
        let set = Set(ids)
        let r = commitTasks(label: "완료항목 정리") { list in
            for i in list.indices where set.contains(list[i].id) {
                list[i].archived = true
            }
        }
        return r.ok ? .done(r.message ?? "") : .failed(r.message ?? "저장 실패")
    }

    /// CorrectStudyDuration: replaces a day's actual minutes ("공부시간 수정").
    func correctStudyDuration(taskId: String, stepId: String?, day: Date, minutes: Int) -> ActionResult {
        guard let t = task(taskId), t.dailyGoals.contains(where: { $0.day.startOfDay == day.startOfDay && $0.stepId == stepId }) else {
            return .failed("기록이 변경되었습니다.")
        }
        if day.startOfDay == todayStudyDay && prefs.dayResults.contains(where: { $0.day.startOfDay == day.startOfDay }) {
            return .failed("오늘 결산을 먼저 취소하세요.")
        }
        var goals = t.dailyGoals
        guard let gi = goals.firstIndex(where: { $0.day.startOfDay == day.startOfDay && $0.stepId == stepId }) else {
            return .failed("기록이 변경되었습니다.")
        }
        if !StudyDuration.correct(&goals[gi], minutes) {
            return .failed("수정할 공부 진척이 없습니다.")
        }
        let r = commitTasks(label: "공부시간 수정") { list in
            if let i = list.firstIndex(where: { $0.id == taskId }) { list[i].dailyGoals = goals }
        }
        if !r.ok { return .failed(r.message ?? "저장 실패") }
        return .done(r.message ?? "공부시간 수정 완료")
    }

    // MARK: Completion

    /// Toggle / SetCompleted: complete or reopen a task ("완료 변경").
    func setCompleted(_ taskId: String, _ done: Bool, resetPreparation: Bool = false, options: ActionOptions = ActionOptions()) -> ActionResult {
        guard let task = self.task(taskId) else { return .failed("") }
        if task.countsAsStudy, let lock = progressLockMessage { return .failed(lock) }
        let current = task.isCompleted || (task.effectiveKind == TaskKinds.study && task.overallProgress >= 100)
        if current == done || task.removedFromSchedule { return .done("") }
        if !done {
            var draft = task
            draft.setCompletionState(false, now: Date())
            draft.archived = false
            if resetPreparation && draft.steps.isEmpty { draft.progressPercent = 0 }
            if let blocked = confirmDraft(draft, isNew: false, options: options) { return blocked }
        }
        var requests: [DurationRequest] = []
        if done && task.countsAsStudy && task.effectiveKind == TaskKinds.study && task.steps.isEmpty,
           let request = durationRequest(task, nil, next: 100) {
            requests.append(request)
        }
        let resolved = resolveDurations(requests, options)
        if let prompt = resolved.prompt { return prompt }
        captureToday()
        let now = Date()
        let r = commitTasks(label: "완료 변경") { list in
            guard let i = list.firstIndex(where: { $0.id == taskId }) else { return }
            if !done { list[i].archived = false }
            list[i].setCompletionState(done, now: now)
            if list[i].effectiveKind == TaskKinds.exam { list[i].examAutoDone = true }
            if !done && resetPreparation && list[i].steps.isEmpty { list[i].progressPercent = 0 }
            StudyJournal.observe(&list, now)
            AppModel.recordDurations(resolved.requests ?? [], in: &list, now: now)
        }
        if !r.ok { return .failed(r.message ?? "완료 또는 공부시간 저장 실패") }
        return .done(r.message ?? "")
    }

    /// SetParentPlanCompleted: parent row of an exam/assignment on a day.
    func setParentPlanCompleted(_ taskId: String, _ done: Bool, day: Date, options: ActionOptions = ActionOptions()) -> ActionResult {
        guard let task = self.task(taskId) else { return .failed("") }
        if task.effectiveKind == TaskKinds.study { return setCompleted(taskId, done, options: options) }
        if task.isCompleted && !done { return setCompleted(taskId, false, resetPreparation: true, options: options) }
        return applyProgress(taskId, [ProgressChange(stepId: nil, percent: done ? 100 : 0, plannedDate: day)], options: options)
    }

    /// SetStepCompleted: check or uncheck a step ("세부계획 완료 변경").
    func setStepCompleted(_ taskId: String, _ stepId: String, _ done: Bool, options: ActionOptions = ActionOptions()) -> ActionResult {
        guard let task = self.task(taskId), let step = task.step(stepId) else { return .done("") }
        if task.countsAsStudy, let lock = progressLockMessage { return .failed(lock) }
        if task.removedFromSchedule || (done && (task.isCompleted || task.archived)) || ((task.isCompleted || step.effectiveProgress == 100) == done) {
            return .done("")
        }
        if !done {
            var draft = task
            draft.archived = false
            draft.setCompletionState(false, now: Date())
            draft.updateStep(stepId) { s in
                s.done = false
                if s.progressPercent == 100 { s.progressPercent = 0 }
            }
            if let blocked = confirmDraft(draft, isNew: false, options: options) { return blocked }
        }
        var requests: [DurationRequest] = []
        if done, let request = durationRequest(task, step, next: 100) {
            requests.append(request)
        }
        let resolved = resolveDurations(requests, options)
        if let prompt = resolved.prompt { return prompt }
        captureToday()
        let now = Date()
        let r = commitTasks(label: "세부계획 완료 변경") { list in
            guard let i = list.firstIndex(where: { $0.id == taskId }) else { return }
            if !done {
                list[i].archived = false
                list[i].setCompletionState(false, now: now)
            }
            list[i].updateStep(stepId) { s in
                s.done = done
                if !done && s.progressPercent == 100 { s.progressPercent = 0 }
            }
            StudyJournal.observe(&list, now)
            AppModel.recordDurations(resolved.requests ?? [], in: &list, now: now)
        }
        if !r.ok { return .failed(r.message ?? "저장 실패") }
        return .done(r.message ?? "")
    }

    // MARK: Progress (진행률 · 남은 공부 일정 §3.6)

    /// MainWindow.ProgressProject on a copy.
    static func projectProgress(_ task: inout TaskItem, _ stepId: String?, _ percent: Int, _ date: Date, _ time: StudyTimeEdit?) {
        if let stepId {
            task.updateStep(stepId) { s in
                s.progressPercent = percent
                s.done = percent == 100
                s.plannedDate = date.startOfDay
                if let time {
                    s.plannedStart = time.start
                    s.plannedEnd = time.end
                    s.estimatedMinutes = time.minutes
                }
            }
        } else {
            task.progressPercent = percent
            task.plannedDate = date.startOfDay
            StudyTime.moveStudy(&task, date, time)
        }
    }

    /// The 진행률 dialog's own checks (date range, capacity, deadline) before ApplyProgress.
    func applyProgressDialog(_ taskId: String, _ changesIn: [ProgressChange], options: ActionOptions = ActionOptions()) -> ActionResult {
        guard let task = self.task(taskId) else { return .failed("이미 완료되었거나 변경된 일정입니다.") }
        let today = Date().startOfDay
        var changes: [ProgressChange] = []
        var originals: [Date] = []
        for var c in changesIn {
            if c.percent < 0 || c.percent > 100 {
                return .failed("각 진행률을 0~100으로 입력하고 날짜를 선택해주세요.")
            }
            let step = task.step(c.stepId)
            let original = (step?.plannedDate ?? WorkloadPlan.defaultDay(task)).startOfDay
            if c.percent == 100 { c.plannedDate = original }
            let date = c.plannedDate.startOfDay
            if date != original {
                let afterCutoff = task.effectiveKind != TaskKinds.study && date > WorkloadPlan.cutoff(task).startOfDay
                let beforePrep = task.preparationDate.map { date < $0.startOfDay } ?? false
                if date < today || afterCutoff || beforePrep {
                    return .failed("새 예정일은 오늘 이후이고 준비 시작일 이후, 시험일/공식 마감 날짜 이내여야 해요.")
                }
            }
            changes.append(c)
            originals.append(original)
        }
        let others = WorkloadPlan.remaining(activeTasks).filter { e in
            guard let p = e.parentTask, p.id == taskId else { return true }
            if changes.count == 1, let only = changes.first?.stepId { return e.step?.id != only }
            return false
        }
        let now = Date()
        var projected: [PlanEntry] = []
        var changedDays: [Date] = []
        for (i, c) in changes.enumerated() {
            let entries = WorkloadPlan.project(task, task.step(c.stepId), c.plannedDate, c.percent, edit: c.timeEdit)
            projected.append(contentsOf: entries)
            if (c.plannedDate.startOfDay != originals[i] || c.timeEdit != nil) && c.percent < 100 {
                for e in entries where !changedDays.contains(e.date) {
                    changedDays.append(e.date)
                }
            }
        }
        if !options.confirmed.contains(.capacity) {
            for day in changedDays {
                let total = others.filter { $0.date == day }.reduce(0) { $0 + $1.minutes } + projected.filter { $0.date == day }.reduce(0) { $0 + $1.minutes }
                if total > StudyAvailability.availableMinutes(prefs.effectiveBlocks, day, now) {
                    return .needsConfirmation(ConfirmationRequest(kind: .capacity, title: "공부 시간 부족",
                                                                  message: "\(Fmt.md.string(from: day)) 공부 가능 시간을 초과해요. 그래도 이 날짜로 변경할까요?",
                                                                  cancelMessage: "일정 변경을 취소했습니다."))
                }
            }
        }
        if !options.confirmed.contains(.deadline) && task.effectiveKind != TaskKinds.study {
            let limit = task.goalDeadline ?? WorkloadPlan.cutoff(task)
            for (i, c) in changes.enumerated() where c.percent < 100 && (c.timeEdit != nil || c.plannedDate.startOfDay != originals[i]) {
                let step = task.step(c.stepId)
                let from = c.timeEdit != nil ? c.timeEdit?.start : step?.plannedStart
                let to = c.timeEdit != nil ? c.timeEdit?.end : step?.plannedEnd
                if let a = from, let b = to, StudyTime.endAt(c.plannedDate, a, b) > limit {
                    return .needsConfirmation(ConfirmationRequest(kind: .deadline, title: "기한 확인",
                                                                  message: "공부 종료 시각이 공식 시험/제출 기한 또는 개인 목표를 넘어요. 그래도 저장할까요?",
                                                                  cancelMessage: "일정 변경을 취소했습니다."))
                }
            }
        }
        return applyProgress(taskId, changes, options: options)
    }

    /// ApplyProgress: per-row percent/date/time/reason, postponement log, journal ("진행률 변경").
    func applyProgress(_ taskId: String, _ changes: [ProgressChange], options: ActionOptions = ActionOptions()) -> ActionResult {
        guard let task = self.task(taskId) else { return .failed("이미 완료되었거나 변경된 일정입니다.") }
        if task.countsAsStudy && progressLockMessage != nil { return .failed("오늘 결산을 먼저 취소하세요.") }
        if task.archived || task.isCompleted || changes.contains(where: { c in c.stepId != nil && task.step(c.stepId) == nil }) {
            return .failed("이미 완료되었거나 변경된 일정입니다.")
        }
        var draft = task
        for c in changes {
            AppModel.projectProgress(&draft, c.stepId, c.percent, c.plannedDate, c.timeEdit)
        }
        if let blocked = confirmDraft(draft, isNew: false, options: options) { return blocked }
        var requests: [DurationRequest] = []
        for c in changes {
            if let request = durationRequest(task, task.step(c.stepId), next: c.percent) {
                requests.append(request)
            }
        }
        let resolved = resolveDurations(requests, options)
        if let prompt = resolved.prompt { return prompt }
        captureToday()
        let now = Date()
        let r = commitTasks(label: "진행률 변경") { list in
            guard let i = list.firstIndex(where: { $0.id == taskId }) else { return }
            var t = list[i]
            let oldDeadline = t.deadline
            for c in changes {
                let step = t.step(c.stepId)
                let original = (step?.plannedDate ?? WorkloadPlan.defaultDay(t)).startOfDay
                PostponementLog.record(&t, step, original, c.plannedDate, c.percent, now, reason: c.reason)
                if let sid = c.stepId {
                    t.updateStep(sid) { s in
                        s.progressPercent = c.percent
                        s.done = c.percent == 100
                        s.plannedDate = c.plannedDate.startOfDay
                        if let time = c.timeEdit {
                            s.plannedStart = time.start
                            s.plannedEnd = time.end
                            s.estimatedMinutes = time.minutes
                        }
                    }
                } else {
                    t.progressPercent = c.percent
                    t.plannedDate = c.plannedDate.startOfDay
                    StudyTime.moveStudy(&t, c.plannedDate, c.timeEdit)
                    if t.deadline != oldDeadline { t.alertStage = 0 }
                }
            }
            list[i] = t
            StudyJournal.observe(&list, now)
            AppModel.recordDurations(resolved.requests ?? [], in: &list, now: now)
        }
        if !r.ok { return .failed(r.message ?? "진행률을 저장하지 못했습니다.") }
        return .done("진행률과 예정일을 저장했어요." + (r.message.map { "\n" + $0 } ?? ""))
    }
}

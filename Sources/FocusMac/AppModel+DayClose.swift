import SwiftUI
import FocusCore

// 오늘 공부 마감 / 결산 취소 / 공부 종료 (MainWindow.DayClose.cs, ExtraWindows.DayReview.cs).
extension AppModel {
    // MARK: Checkpoint transaction

    /// FinishDayClose: commits (keepClosed) or rolls back the preferences side.
    func finishDayClose(_ checkpointIn: DayCloseCheckpoint, keepClosed: Bool) -> (ok: Bool, message: String) {
        var checkpoint = checkpointIn
        let previousResults = prefs.dayResults
        let previousEnded = prefs.lastStudyEnded
        let previousPhase = checkpoint.phase
        var p = prefs
        if keepClosed {
            if !checkpoint.reportOnly {
                var results = p.dayResults.filter { $0.day.startOfDay != checkpoint.day.startOfDay }
                results.append(checkpoint.result)
                p.dayResults = results
                p.lastStudyEnded = checkpoint.result.closedAt
            }
            checkpoint.phase = .closed
            p.closeCheckpoint = checkpoint
        } else {
            p.dayResults = p.dayResults.filter { !($0.day.startOfDay == checkpoint.day.startOfDay && $0.closedAt == checkpoint.result.closedAt) }
            p.lastStudyEnded = checkpoint.previousEnded
            p.closeCheckpoint = nil
        }
        prefs = p
        if let error = savePrefsQuietly() {
            var back = prefs
            back.dayResults = previousResults
            back.lastStudyEnded = previousEnded
            checkpoint.phase = previousPhase
            back.closeCheckpoint = checkpoint
            prefs = back
            return (false, "마감/되돌리기 복구 기록을 보존했습니다. 설정 저장 후 다시 시도하세요. " + error)
        }
        return (true, "")
    }

    /// RecoverDayClose: finishes an interrupted close/undo transaction at startup.
    func recoverDayClose() -> (ok: Bool, message: String) {
        guard let checkpoint = prefs.closeCheckpoint, checkpoint.phase != .closed else { return (true, "") }
        if !store.tasksLoaded || !store.prefsLoaded {
            return (false, "마감 복구 보류: 일정 또는 설정 파일을 읽을 수 없습니다.")
        }
        if prefs.dayResults.contains(where: { $0.day.startOfDay == checkpoint.day.startOfDay && $0.closedAt != checkpoint.result.closedAt }) {
            return (false, "마감 복구 보류: 다른 결산 데이터가 있어 원본을 보존했습니다.")
        }
        let before = checkpoint.matches(tasks, after: false)
        let after = checkpoint.matches(tasks, after: true)
        if !before && !after {
            return (false, "마감 복구 보류: 관련 일정이 변경되어 자동 복구하지 않았습니다. 백업과 현재 일정을 확인하세요.")
        }
        let keepClosed = checkpoint.phase == .closing ? after : (!before && after)
        return finishDayClose(checkpoint, keepClosed: keepClosed)
    }

    /// RetryDayClose ("마감 기록을 확인했습니다.").
    func retryDayClose() -> ActionResult {
        let r = recoverDayClose()
        if !r.ok { return .failed(r.message) }
        return .done("마감 기록을 확인했습니다.")
    }

    func hasDayCloseCheckpoint(_ day: Date) -> Bool {
        guard let c = prefs.closeCheckpoint, c.phase == .closed, c.day.startOfDay == day.startOfDay else { return false }
        return prefs.dayResults.contains { $0.day.startOfDay == day.startOfDay && $0.closedAt == c.result.closedAt }
    }

    /// CanCancelDayClose: today's report, or an older one with a full checkpoint.
    func canCancelDayClose(_ day: Date) -> Bool {
        guard prefs.dayResults.contains(where: { $0.day.startOfDay == day.startOfDay }) else { return false }
        if day.startOfDay == StudyTime.studyDay(Date()) { return true }
        return hasDayCloseCheckpoint(day) && prefs.closeCheckpoint?.reportOnly == false
    }

    /// UndoDayClose (결산 취소). Asks `.cancelClose` with the full or report-only text.
    func undoDayClose(_ dayIn: Date, options: ActionOptions = ActionOptions()) -> ActionResult {
        let day = dayIn.startOfDay
        let recovery = recoverDayClose()
        if !recovery.ok { return .failed(recovery.message) }
        if !store.tasksLoaded || !store.prefsLoaded {
            return .failed("일정 또는 설정 파일을 먼저 복구해 주세요.")
        }
        let results = prefs.dayResults.filter { $0.day.startOfDay == day }
        if results.count != 1 || !canCancelDayClose(day) {
            return .failed("취소할 수 있는 결산이 없거나 중복 결산이 있습니다.")
        }
        if !DayCloseCheckpoint.hasUniqueIds(tasks) {
            return .failed("중복 일정 식별자가 있어 결산을 취소하지 않았습니다.")
        }
        let result = results[0]
        let originalCheckpoint = prefs.closeCheckpoint
        let fullRestore = hasDayCloseCheckpoint(day) && originalCheckpoint?.reportOnly == false && (originalCheckpoint?.matches(tasks, after: true) ?? false)
        let isToday = day == StudyTime.studyDay(Date())
        if !fullRestore && !isToday {
            return .failed("지난 공부일의 마감 전 일정을 안전하게 복원할 수 없습니다.")
        }
        if !options.confirmed.contains(.cancelClose) {
            let text = fullRestore
                ? "결산을 취소하고 마감 직전 일정·진행률·미룸 기록으로 되돌릴까요? 타이머 기록은 유지됩니다."
                : "마감 전 복원 정보가 없거나 마감 뒤 일정이 수정되었습니다. 결산만 취소하고 현재 일정·진행률·미룸 기록을 유지할까요? 타이머 기록은 유지되며 다시 공부를 마감할 수 있습니다."
            return .needsConfirmation(ConfirmationRequest(kind: .cancelClose, title: "결산 취소", message: text, cancelMessage: ""))
        }
        var checkpoint: DayCloseCheckpoint
        if fullRestore, let c = originalCheckpoint {
            checkpoint = c
        } else {
            // Never invent a pre-close plan for a legacy/edited report.
            var previousEnded: Date?
            if let ended = prefs.lastStudyEnded, StudyTime.studyDay(ended) != day {
                previousEnded = ended
            } else {
                previousEnded = prefs.dayResults.filter { $0.day.startOfDay < day }.compactMap { $0.closedAt }.max()
            }
            checkpoint = DayCloseCheckpoint.forReportCancellation(tasks, result, previousEnded)
        }
        checkpoint.phase = .undoing
        prefs.closeCheckpoint = checkpoint
        if let prepareError = savePrefsQuietly() {
            prefs.closeCheckpoint = originalCheckpoint
            return .failed(prepareError)
        }
        var working = tasks
        checkpoint.apply(&working, after: false)
        let saved = store.saveTasksResult(working)
        if !saved.committed {
            prefs.closeCheckpoint = originalCheckpoint
            let restoreError = savePrefsQuietly()
            if restoreError != nil { prefs.closeCheckpoint = checkpoint }
            return .failed((saved.message ?? "일정 저장 실패") + (restoreError.map { "\n" + $0 } ?? ""))
        }
        tasks = working
        let finish = finishDayClose(checkpoint, keepClosed: false)
        if !finish.ok { return .failed(finish.message) }
        // Sync previously sealed goals with the current checkboxes.
        if isToday {
            var copy = tasks
            if StudyJournal.observe(&copy, Date()) {
                tasks = copy
                if let syncError = store.saveTasksResult(tasks).message {
                    notify(syncError)
                }
            }
        }
        updateUndo()
        return .done(saved.message ?? "")
    }

    // MARK: Close the day (§3.10)

    /// Rows of the close dialog: priority desc, then official cutoff.
    func closeDayRows() -> [StudyPlanRow] {
        let day = todayStudyDay
        let rows = StudyPlanRow.dueForClose(activeTasks, day, now: Date())
        return rows.enumerated().sorted { x, y in
            let ra = TaskPriority.rank(x.element.task.priority)
            let rb = TaskPriority.rank(y.element.task.priority)
            if ra != rb { return ra > rb }
            let ca = WorkloadPlan.cutoff(x.element.task)
            let cb = WorkloadPlan.cutoff(y.element.task)
            if ca != cb { return ca < cb }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Overnight plans still running ("아직 이어질 야간 공부 {n}개 …").
    func closeDayContinuingCount() -> Int {
        let day = todayStudyDay
        let due = StudyPlanRow.due(activeTasks, day).filter { $0.task.countsAsStudy }.count
        return due - StudyPlanRow.dueForClose(activeTasks, day, now: Date()).count
    }

    /// Default "남은 작업을 할 날짜": tomorrow, or the day after for a pre-06:00 slot; never ≤ row day.
    func closeDayDefaultDate(_ row: StudyPlanRow) -> Date {
        let day = todayStudyDay
        let slot = StudyTime.times(row.task, row.step)
        var next = day.addingDays((slot.0.map { $0 < 6 * 3600 } ?? false) ? 2 : 1)
        if next <= row.day { next = row.day.addingDays(1) }
        return next
    }

    /// 오늘 계획 체크 완료 · 브리핑: dialog checks + MainWindow.CloseDay.
    func closeDay(_ changes: [DailyCloseChange], options: ActionOptions = ActionOptions()) -> ActionResult {
        let day = todayStudyDay
        for c in changes {
            if c.percent < 0 || c.percent > 100 {
                return .failed("완료율 0~100%와 남은 작업의 내일 이후 날짜를 모두 입력해주세요.")
            }
            if c.percent < 100 && (c.date.startOfDay <= c.row.day || StudyTime.reportDay(c.row.task, c.row.step, c.date) <= day) {
                return .failed("완료율 0~100%와 남은 작업의 내일 이후 날짜를 모두 입력해주세요.")
            }
        }
        // Never silently pretend that a missed deadline was met.
        if !options.confirmed.contains(.closeOfficial) {
            let late = changes.contains { c in
                guard c.percent < 100 && c.row.task.effectiveKind != TaskKinds.study else { return false }
                let cutoff = WorkloadPlan.cutoff(c.row.task)
                if c.date.startOfDay >= cutoff.startOfDay { return true }
                if let a = c.row.step?.plannedStart, let b = c.row.step?.plannedEnd, StudyTime.endAt(c.date, a, b) > cutoff { return true }
                return false
            }
            if late {
                return .needsConfirmation(ConfirmationRequest(kind: .closeOfficial, title: "마감 확인",
                                                              message: "공식 시험/제출일 당일 또는 이후로 미루는 작업이 있어요. 공식 기한은 바뀌지 않습니다. 그래도 남은 작업을 기록할까요?",
                                                              cancelMessage: ""))
            }
        }
        if !options.confirmed.contains(.capacity) {
            let remainingPlans = WorkloadPlan.remaining(activeTasks).filter { e in
                !changes.contains { $0.row.task.id == e.parentTask?.id && $0.row.step?.id == e.step?.id && e.parentTask != nil }
            }
            var movedPlans: [PlanEntry] = []
            for c in changes where c.percent < 100 {
                movedPlans.append(contentsOf: WorkloadPlan.project(c.row.task, c.row.step, c.date, c.percent))
            }
            var days: [Date] = []
            for e in movedPlans where !days.contains(e.date) {
                days.append(e.date)
            }
            for d in days {
                let total = remainingPlans.filter { $0.date == d }.reduce(0) { $0 + $1.minutes } + movedPlans.filter { $0.date == d }.reduce(0) { $0 + $1.minutes }
                let capacity = StudyAvailability.availableMinutes(prefs.effectiveBlocks, d, Date())
                if total > capacity {
                    return .needsConfirmation(ConfirmationRequest(kind: .capacity, title: "공부 시간 부족",
                                                                  message: "\(Fmt.md.string(from: d)) 계획 \(WorkloadPlan.duration(total)) / 공부 가능 \(WorkloadPlan.duration(capacity)). 그래도 옮길까요?",
                                                                  cancelMessage: ""))
                }
            }
        }
        if !options.confirmed.contains(.closeFixed) && changes.contains(where: { $0.percent < 100 && ScheduleConflicts.fixed($0.row.task, $0.row.step) }) {
            return .needsConfirmation(ConfirmationRequest(kind: .closeFixed, title: "고정 일정 변경",
                                                          message: "고정된 공부 계획도 선택한 날짜로 직접 이동합니다. 계속할까요?", cancelMessage: ""))
        }
        return performCloseDay(day, changes, options: options)
    }

    /// MainWindow.CloseDay (transaction with checkpoint).
    func performCloseDay(_ day: Date, _ changes: [DailyCloseChange], options: ActionOptions) -> ActionResult {
        let now = Date()
        if day.startOfDay != StudyTime.studyDay(now) { return .failed("날짜가 바뀌었습니다. 다시 열어주세요.") }
        let due = StudyPlanRow.dueForClose(activeTasks, day, now: now)
        let matchesDue = due.count == changes.count && due.allSatisfy { r in
            changes.contains { $0.row.task.id == r.task.id && $0.row.step?.id == r.step?.id }
        }
        if !matchesDue { return .failed("오늘 계획이 변경되었습니다. 다시 열어주세요.") }
        let recovery = recoverDayClose()
        if !recovery.ok { return .failed(recovery.message) }
        if prefs.dayResults.contains(where: { $0.day.startOfDay == day.startOfDay }) { return .failed("이미 마감한 공부일입니다.") }
        if !DayCloseCheckpoint.hasUniqueIds(tasks) {
            return .failed("중복 일정 식별자가 발견되었습니다. 원본 보호를 위해 마감하지 않았습니다.")
        }
        var drafts = activeTasks
        for c in changes {
            guard let i = drafts.firstIndex(where: { $0.id == c.row.task.id }) else { continue }
            AppModel.projectProgress(&drafts[i], c.row.step?.id, c.percent, c.percent == 100 ? c.row.day : c.date, nil)
        }
        if let blocked = confirmScheduleWarnings(drafts, options: options, cancelMessage: "겹치는 일정 변경을 취소했습니다.") {
            return blocked
        }
        var requests: [DurationRequest] = []
        for c in changes {
            guard let current = task(c.row.task.id) else { continue }
            if let request = durationRequest(current, c.row.step.flatMap { current.step($0.id) }, next: c.percent) {
                requests.append(request)
            }
        }
        let resolved = resolveDurations(requests, options)
        if let prompt = resolved.prompt { return prompt }
        if day.startOfDay != StudyTime.studyDay(Date()) { return .failed("공부일이 변경되었습니다.") }
        // Persist the observed pre-close ledger before preparing the transaction.
        var baseline = tasks
        StudyJournal.observe(&baseline, Date())
        let baselineSave = store.saveTasksResult(baseline)
        if !baselineSave.committed { return .failed(baselineSave.message ?? "마감 전 기록을 저장하지 못했습니다.") }
        tasks = baseline
        let before = tasks.map { DayCloseTaskState.capture($0, day) }
        let previousCheckpoint = prefs.closeCheckpoint
        var working = tasks
        let stamp = Date()
        for c in changes {
            guard let i = working.firstIndex(where: { $0.id == c.row.task.id }) else { continue }
            var t = working[i]
            let step = c.row.step.flatMap { t.step($0.id) }
            PostponementLog.record(&t, step, c.row.day, c.date, c.percent, stamp, reason: c.reason)
            if let step {
                t.updateStep(step.id) { s in
                    s.progressPercent = c.percent
                    s.done = c.percent == 100
                    if c.percent < 100 { s.plannedDate = c.date.startOfDay }
                }
            } else {
                t.progressPercent = c.percent
                if c.percent < 100 {
                    t.plannedDate = c.date.startOfDay
                    let previousDeadline = t.deadline
                    StudyTime.moveStudy(&t, c.date)
                    if t.deadline != previousDeadline { t.alertStage = 0 }
                } else if t.effectiveKind == TaskKinds.study {
                    t.isCompleted = true
                    t.completedAt = stamp
                }
            }
            working[i] = t
        }
        StudyJournal.observe(&working, stamp)
        AppModel.recordDurations(resolved.requests ?? [], in: &working, now: stamp)
        for i in working.indices where working[i].countsAsStudy {
            var t = working[i]
            var goals = t.dailyGoals
            if !t.archived {
                // Preserve already checked items even if imported without a daily ledger.
                func includeChecked(_ step: TaskStep?, _ stepId: String?, _ title: String, _ planned: Date, _ percent: Int, _ minutes: Int) {
                    if StudyTime.reportDay(t, step, planned) == day.startOfDay && percent == 100 && !goals.contains(where: { $0.day.startOfDay == day.startOfDay && $0.stepId == stepId }) {
                        var g = DailyStudyGoal(day: day.startOfDay, stepId: stepId, title: title, baseline: 100, current: 100, estimatedMinutes: minutes)
                        g.closed = true
                        goals.append(g)
                    }
                }
                let steps = t.steps
                if steps.isEmpty {
                    includeChecked(nil, nil, t.title, WorkloadPlan.defaultDay(t), t.overallProgress, StudyTime.effectiveEstimate(t))
                } else {
                    for step in steps {
                        includeChecked(step, step.id, t.title + " · " + step.title, step.plannedDate ?? WorkloadPlan.defaultDay(t), t.isCompleted ? 100 : step.effectiveProgress, step.effectiveEstimatedMinutes)
                    }
                }
            }
            for gi in goals.indices where goals[gi].day.startOfDay == day.startOfDay {
                let g = goals[gi]
                let step = t.step(g.stepId)
                let anchor = step?.plannedDate ?? WorkloadPlan.defaultDay(t)
                let clock = StudyTime.times(t, step)
                let begunSlice = g.sliceWholeEstimate != nil && (clock.0.map { anchor.startOfDay.adding(seconds: $0) <= stamp } ?? false)
                if g.creditOnly || g.moved || g.current >= 100 || begunSlice || StudyPlanRow.canClose(t, step, anchor, day, stamp) {
                    goals[gi].closed = true
                }
            }
            t.dailyGoals = goals
            // A standalone study already at 100% is a real completed task.
            if !t.archived && t.effectiveKind == TaskKinds.study && t.steps.isEmpty
                && StudyTime.reportDay(t, nil, WorkloadPlan.defaultDay(t)) == day.startOfDay && t.overallProgress == 100 && !t.isCompleted {
                t.isCompleted = true
                t.completedAt = stamp
            }
            working[i] = t
        }
        let after = working.map { DayCloseTaskState.capture($0, day) }
        var p = prefs
        let result = FocusMetrics.createFinalResult(working, &p, day, now: stamp)
        let checkpoint = DayCloseCheckpoint(day: day, previousEnded: prefs.lastStudyEnded, result: result, phase: .closing, patches: DayCloseCheckpoint.diff(before, after))
        p.closeCheckpoint = checkpoint
        prefs = p
        if let prepareError = savePrefsQuietly() {
            prefs.closeCheckpoint = previousCheckpoint
            return .failed(prepareError)
        }
        let saved = store.saveTasksResult(working)
        if !saved.committed {
            prefs.closeCheckpoint = previousCheckpoint
            let restoreError = savePrefsQuietly()
            if restoreError != nil { prefs.closeCheckpoint = checkpoint }
            return .failed((saved.message ?? "오늘 계획을 저장하지 못했습니다.") + (restoreError.map { "\n" + $0 } ?? ""))
        }
        tasks = working
        let finish = finishDayClose(checkpoint, keepClosed: true)
        if !finish.ok { return .failed(finish.message) }
        undoStack.clear()
        updateUndo()
        showDayClose = false
        showStudyReview = true
        return .done(saved.message ?? "")
    }

    // MARK: End study (⋯ → 오늘 공부 종료)

    /// EndStudy: review if already closed, otherwise stop focus (confirm) and open the close dialog.
    func endStudy(options: ActionOptions = ActionOptions()) -> ActionResult {
        if !store.prefsLoaded { return .failed("설정 읽기에 실패해 설정 저장을 중지했습니다.") }
        let recovery = recoverDayClose()
        if !recovery.ok { return .failed(recovery.message) }
        if todayClosed {
            showStudyReview = true
            return .done("")
        }
        if focusActive && !options.confirmed.contains(.stopFocus) {
            return .needsConfirmation(ConfirmationRequest(kind: .stopFocus, title: "공부 마감",
                                                          message: "진행 중인 집중 세션을 종료하고 현재 기록을 저장한 뒤 마감할까요?", cancelMessage: ""))
        }
        if focusActive { stopFocus() }
        let focusRecovery = recoverPendingFocus()
        if !focusRecovery.ok { return .failed(focusRecovery.message) }
        if !focusRecovery.message.isEmpty { notify(focusRecovery.message) }
        showDayClose = true
        return .done("")
    }

    /// Data of the §3.11 review card.
    func studyReview() -> StudyReview {
        StudyReview.build(history: tasks, prefs: prefs, now: Date())
    }
}

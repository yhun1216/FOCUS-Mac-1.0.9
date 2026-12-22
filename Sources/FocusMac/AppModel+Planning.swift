import SwiftUI
import FocusCore

/// Preview of 갑작스러운 일정 · 재계획 (§3.15).
struct ReplanPreview {
    var block: UnavailableBlock
    var blocks: [UnavailableBlock]
    var from: Date
    var until: Date
    var impacted: [CalendarSlot]
    var result: RecoveryPlanner.Result
    var policy: RecoveryPlanner.Policy
    var unresolved: [CalendarSlot]
    var oldBlocks: [UnavailableBlock]

    /// "공부 불가: MM.dd HH:mm–MM.dd HH:mm"
    var header: String {
        "공부 불가: \(Fmt.monthDayTime.string(from: from))–\(Fmt.monthDayTime.string(from: until))"
    }

    /// (title, "MM.dd HH:mm–HH:mm → MM.dd HH:mm–HH:mm") per move.
    var moveLines: [(title: String, change: String)] {
        result.offers.map { (o: RecoveryPlanner.Offer) -> (title: String, change: String) in
            let a = o.source.startAt.map { Fmt.monthDayTime.string(from: $0) } ?? ""
            let b = o.source.endAt.map { Fmt.time.string(from: $0) } ?? ""
            return (title: o.source.title, change: "\(a)–\(b) → \(Fmt.monthDayTime.string(from: o.start))–\(Fmt.time.string(from: o.end))")
        }
    }

    /// "{title} · 공식 일정 유지, 직접 확인" / "· 고정 일정, 직접 확인" / "· 자동 배치 불가, 직접 확인".
    var unresolvedLines: [String] {
        unresolved.map { s in
            s.title + (s.official ? " · 공식 일정 유지, 직접 확인" : s.fixed ? " · 고정 일정, 직접 확인" : " · 자동 배치 불가, 직접 확인")
        }
    }

    var emptyLine: String? { impacted.isEmpty ? "겹치는 시간 지정 공부 계획이 없습니다." : nil }

    static let note = "시간 미정 계획은 자동 이동하지 않습니다. 적용하면 공부 불가 시간과 이동 계획을 따로 저장합니다. 실행 취소는 공부 계획에만 적용됩니다."
}

extension AppModel {
    /// Credit lookup used by the planners (StudyJournal ledger, snapshot of the tasks).
    func creditedLookup() -> (Date) -> Int {
        let history = tasks
        return { day in StudyJournal.credited(history, day) }
    }

    // MARK: Deadline alerts (§1.11)

    /// CheckAlerts: stage 1 ≤ 60 min, 2 ≤ 10 min, 3 ≤ 0 on Deadline.
    func checkAlerts(_ current: Date) -> Bool {
        guard prefs.alerts else { return false }
        var messages: [String] = []
        var dirty = false
        var working = tasks
        for i in working.indices where !working[i].archived && !working[i].isCompleted {
            let t = working[i]
            let left = t.deadline.timeIntervalSince(current) / 60
            let stage = left <= 0 ? 3 : left <= 10 ? 2 : left <= 60 ? 1 : 0
            if stage <= t.alertStage { continue }
            working[i].alertStage = stage
            dirty = true
            if left > -1 {
                messages.append(t.title + " · " + (stage == 3 ? "기한 도달" : stage == 2 ? "10분 이내" : "1시간 이내"))
            } else if left > -60 {
                messages.append(t.title + " · 기한 초과")
            }
        }
        if dirty { tasks = working }
        if messages.isEmpty { return dirty }
        var text = messages.prefix(5).joined(separator: "\n")
        if messages.count > 5 { text += "\n외 \(messages.count - 5)개" }
        notify(text)
        return true
    }

    // MARK: Backups (MainWindow.Backup.cs)

    func dailyBackup(_ current: Date) {
        let day = current.startOfDay
        if lastBackupAttempt == day || !store.tasksLoaded || !store.prefsLoaded || checkpointPending { return }
        lastBackupAttempt = day
        do {
            try FullBackup(directory: store.directory).daily(current)
            backupStatus = ""
        } catch {
            backupStatus = "전체 자동 백업 실패: " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Full backup folders followed by tasks.json snapshots (newest first).
    func backups() -> [URL] {
        FullBackup(directory: store.directory).backups() + store.backups() + store.dailyBackups()
    }

    /// BackupNow: saves both files, then creates a manual full backup.
    func backupNow() -> String? {
        if !store.tasksLoaded || !store.prefsLoaded { return "현재 데이터가 손상되어 백업할 수 없습니다." }
        if checkpointPending { return "마감 복구를 먼저 완료하세요." }
        let saved = store.saveTasksResult(tasks)
        if !saved.committed { return saved.message ?? "일정 저장 실패" }
        if let error = savePrefsQuietly() { return error }
        do {
            try FullBackup(directory: store.directory).create(Date(), "manual")
        } catch {
            return "전체 백업 실패: " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        return saved.message
    }

    /// RestoreBackup: full backups are staged for the next launch; snapshots restore now.
    func restoreBackup(_ url: URL) -> String? {
        if focusActive { return "진행 중인 집중 세션을 먼저 종료하세요." }
        if checkpointPending { return "마감 복구를 먼저 완료하세요." }
        let full = FullBackup(directory: store.directory)
        if full.backups().contains(where: { $0.standardizedFileURL.path == url.standardizedFileURL.path }) {
            do {
                try full.stage(url, Date())
                return "전체 복원 준비 완료. 프로그램을 종료한 뒤 다시 실행하면 적용됩니다."
            } catch {
                return "복원 준비 실패: " + ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        let outcome = store.restore(url)
        guard let restored = outcome.0 else { return outcome.1 }
        undoStack.clear()
        stopFocus()
        tasks = restored
        updateUndo()
        return nil
    }

    /// Legacy name used by the phase-1 settings view.
    func restore(_ url: URL) {
        if let message = restoreBackup(url) {
            notify(message)
        } else {
            notify("백업에서 복원했습니다.")
        }
    }

    // MARK: Automatic daily briefing (§1.13)

    func maybeBriefing(_ current: Date) {
        let day = StudyTime.studyDay(current)
        let hour = DotNetDate.calendar.component(.hour, from: current)
        if !canPlanChanges || !prefs.autoBriefing || prefs.lastBriefingDay?.startOfDay == day || briefingAttemptDay == day { return }
        if hour < 6 || hour >= 23 || toast != nil || focusActive || todayClosed { return }
        let minute = current.timeOfDayMinutes
        if StudyAvailability.slices(prefs.effectiveBlocks, current.startOfDay).contains(where: { Double($0.start) <= minute && minute < Double($0.end) }) { return }
        let active = activeTasks
        if !active.contains(where: { !$0.isCompleted }) { return }
        let blocks = prefs.effectiveBlocks
        let next = AcademicAssistant.recommend(active, blocks, current, examMode: AcademicProfile.examMode(prefs, current))
        let risk = FocusRisk.evaluate(active, blocks, current, dailyGoal: prefs.dailyGoalMinutes, actual: creditedLookup(), useFullCapacity: true).first { $0.level >= 2 }
        var message = "오늘의 브리핑\n"
        if let next {
            message += "지금 추천: " + next.title
        } else {
            message += AcademicAssistant.noRecommendation(active, blocks, current)
        }
        if let risk { message += "\n마감 확인: " + risk.task.title }
        briefingAttemptDay = day
        prefs.lastBriefingDay = day
        if let error = savePrefsQuietly() {
            prefs.lastBriefingDay = nil
            notify(error)
            return
        }
        notify(message, silent: true)
    }

    // MARK: Risk, briefing and recommendation data

    /// FocusRisk.Assess for the current schedule (all levels).
    func riskAssessment() -> [FocusRisk.Warning] {
        FocusRisk.assess(activeTasks, prefs.effectiveBlocks, Date(), dailyGoal: prefs.dailyGoalMinutes, actual: creditedLookup(), useFullCapacity: true)
    }

    /// Warnings with level > 0.
    var riskWarnings: [FocusRisk.Warning] {
        riskAssessment().filter { $0.level > 0 }
    }

    /// Sidebar badge number: level-3 + level-2 warnings (RiskBadge).
    var riskBadgeCount: Int {
        riskWarnings.filter { $0.level >= 2 }.count
    }

    /// 오늘 브리핑 / 3일 브리핑 snapshot (§manager 1.4).
    func briefing() -> BriefingData.Snapshot {
        BriefingData.create(tasks, prefs.effectiveBlocks, now: Date(), goal: prefs.goalFor(todayStudyDay), goalFor: prefs.goalFor)
    }

    /// 지금 추천 or nil.
    func recommendation() -> AcademicAssistant.Next? {
        let current = Date()
        return AcademicAssistant.recommend(activeTasks, prefs.effectiveBlocks, current, examMode: AcademicProfile.examMode(prefs, current))
    }

    func noRecommendationText() -> String {
        AcademicAssistant.noRecommendation(activeTasks, prefs.effectiveBlocks, Date())
    }

    /// Widget groups (§1.3) for the current scope.
    func widgetGroups() -> [WidgetGroups.Group] {
        WidgetGroups.build(tasks, now, todayOnly: prefs.todayOnly)
    }

    /// Fold/mini counter (done, total).
    func todayCounts() -> (done: Int, total: Int) {
        StudyPlanRow.todayCounts(tasks, todayStudyDay)
    }

    /// Widget scope toggle (오늘 / 전체).
    func toggleScope() {
        prefs.todayOnly.toggle()
        savePrefs()
    }

    // MARK: Bulk edit (공부 계획 일괄 편집 §3.17) and timetable move/resize

    func buildScheduleBatch(_ edits: [ScheduleBatch.Edit]) -> (preview: ScheduleBatch.Preview?, message: String) {
        let r = ScheduleBatch.tryBuild(activeTasks, edits, now: Date(), liveTaskId: focusLockedTaskId)
        return (r.0, r.1)
    }

    /// Signatures of the tasks a preview touches (pass back to `applyScheduleBatch`).
    func batchSignatures(_ preview: ScheduleBatch.Preview) -> [String: String] {
        var result: [String: String] = [:]
        for c in preview.changes {
            if let current = task(c.before.id) { result[current.id] = ScheduleBatch.signature(current) }
        }
        return result
    }

    /// ApplyScheduleBatch ("일정 일괄 편집").
    func applyScheduleBatch(_ edits: [ScheduleBatch.Edit], expected: [String: String], options: ActionOptions = ActionOptions()) -> ActionResult {
        if !store.tasksLoaded || !store.prefsLoaded || checkpointPending { return .failed("데이터 복구를 먼저 완료하세요.") }
        func matches() -> Bool {
            if !edits.allSatisfy({ expected[$0.target.taskId] != nil }) { return false }
            return expected.allSatisfy { pair in activeTasks.contains { $0.id == pair.key && ScheduleBatch.signature($0) == pair.value } }
        }
        if !matches() { return .failed("미리보기 이후 일정이 변경되었습니다. 다시 확인하세요.") }
        let built = buildScheduleBatch(edits)
        guard let preview = built.preview else { return .failed(built.message) }
        if let blocked = confirmScheduleWarnings(preview.proposed, options: options, cancelMessage: "변경을 취소했습니다.") { return blocked }
        captureToday()
        let current = Date()
        let r = commitTasks(label: "일정 일괄 편집") { list in
            for c in preview.changes {
                guard let i = list.firstIndex(where: { $0.id == c.before.id }) else { continue }
                var t = list[i]
                let step = c.oldStep.flatMap { t.step($0.id) }
                PostponementLog.record(&t, step, c.oldDay, c.newDay, step?.effectiveProgress ?? t.overallProgress, current, reason: "일정 일괄 편집", manual: false)
                t.priority = c.after.priority
                if let oldStep = c.oldStep, let afterStep = c.newStep {
                    t.updateStep(oldStep.id) { s in
                        s.scheduleFixed = afterStep.scheduleFixed
                        s.plannedDate = afterStep.plannedDate
                        s.plannedStart = afterStep.plannedStart
                        s.plannedEnd = afterStep.plannedEnd
                    }
                } else {
                    t.scheduleFixed = c.after.scheduleFixed
                    t.plannedDate = c.after.plannedDate
                    t.startTime = c.after.startTime
                    t.deadline = c.after.deadline
                    t.alertStage = c.after.alertStage
                }
                list[i] = t
            }
            StudyJournal.observe(&list, current)
        }
        if !r.ok { return .failed(r.message ?? "일괄 저장에 실패했습니다.") }
        return .done("\(edits.count)개 공부 계획 수정 완료" + (r.message.map { "\n" + $0 } ?? ""))
    }

    /// Timetable drag/resize: one edit with explicit start/end (TimetableView.ApplySlot).
    func moveSlot(taskId: String, stepId: String?, start: Date, end: Date, options: ActionOptions = ActionOptions()) -> ActionResult {
        let edits = [ScheduleBatch.Edit(target: ScheduleBatch.Selection(taskId: taskId, stepId: stepId), shiftDays: 0, fixed: nil, priority: nil, newStart: start, newEnd: end)]
        let built = buildScheduleBatch(edits)
        guard let preview = built.preview else { return .failed(built.message) }
        return applyScheduleBatch(edits, expected: batchSignatures(preview), options: options)
    }

    /// Legacy drag helper: shifts a block by minutes (5-minute snap).
    func move(taskId: String, stepId: String?, byMinutes delta: Int) {
        guard let t = task(taskId) else { return }
        guard let slot = ScheduleConflicts.slots([t]).first(where: { $0.key == ScheduleConflicts.key(taskId, stepId) }) else { return }
        let next = TimetableGeometry.move(slot.start, slot.end, dayDelta: 0, minuteDelta: Double(delta), resize: false)
        run { options in self.moveSlot(taskId: taskId, stepId: stepId, start: next.start, end: next.end, options: options) }
    }

    /// Legacy resize helper.
    func resize(taskId: String, stepId: String?, byMinutes delta: Int) {
        guard let t = task(taskId) else { return }
        guard let slot = ScheduleConflicts.slots([t]).first(where: { $0.key == ScheduleConflicts.key(taskId, stepId) }) else { return }
        let next = TimetableGeometry.move(slot.start, slot.end, dayDelta: 0, minuteDelta: Double(delta), resize: true)
        run { options in self.moveSlot(taskId: taskId, stepId: stepId, start: next.start, end: next.end, options: options) }
    }

    // MARK: Automatic recovery (일정 자동 배치)

    func buildRecoveryPlan(weekStart: Date, policy: RecoveryPlanner.Policy? = nil, onlyKeys: Set<String>? = nil) -> RecoveryPlanner.Result {
        RecoveryPlanner.propose(activeTasks, prefs.effectiveBlocks, now: Date(), weekStart: weekStart, dailyGoal: prefs.dailyGoalMinutes,
                                actual: creditedLookup(), liveTaskId: focusLockedTaskId, liveEnd: focusReservedUntil, policy: policy, onlyKeys: onlyKeys, goalFor: prefs.goalFor)
    }

    /// ApplyRecoveryPlan ("일정 자동 배치").
    func applyRecoveryPlan(_ offers: [RecoveryPlanner.Offer], policy: RecoveryPlanner.Policy? = nil, blocks: [UnavailableBlock]? = nil) -> ActionResult {
        let current = Date()
        if !store.prefsLoaded { return .failed("설정 읽기에 실패해 설정 저장을 중지했습니다.") }
        let effective = blocks.map { prefs.withEvents($0) } ?? prefs.effectiveBlocks
        if let error = RecoveryPlanner.validate(offers, activeTasks, effective, now: current, dailyGoal: prefs.dailyGoalMinutes, actual: creditedLookup(),
                                                liveTaskId: focusLockedTaskId, liveEnd: focusReservedUntil, policy: policy, goalFor: prefs.goalFor) {
            return .failed(error)
        }
        captureToday()
        let manual = policy?.manual == true
        let r = commitTasks(label: "일정 자동 배치") { list in
            for offer in offers {
                let source = offer.source
                guard let i = list.firstIndex(where: { $0.id == source.task.id }) else { continue }
                var t = list[i]
                let step = source.step.flatMap { t.step($0.id) }
                PostponementLog.record(&t, step, source.day, offer.start.startOfDay, source.progress, current,
                                       reason: (manual ? "직접 일정 이동: " : "일정 복구: ") + offer.reason, manual: manual)
                var moves = t.recoveryMoves
                moves.append(PlanRecoveryEvent(stepId: step?.id, recordedAt: current, fromDay: source.day, fromStart: source.startAt, fromEnd: source.endAt,
                                               toStart: offer.start, toEnd: offer.end, progress: source.progress, reason: offer.reason))
                t.recoveryMoves = moves
                if let step {
                    t.updateStep(step.id) { s in
                        s.plannedDate = offer.start.startOfDay
                        s.plannedStart = Int(offer.start.timeOfDaySeconds)
                        s.plannedEnd = Int(offer.end.timeOfDaySeconds)
                    }
                } else {
                    t.plannedDate = offer.start.startOfDay
                    t.startTime = offer.start
                    t.deadline = offer.end
                    t.alertStage = 0
                }
                list[i] = t
            }
            StudyJournal.observe(&list, current)
        }
        if !r.ok { return .failed(r.message ?? "일정 복구 저장에 실패해 모든 변경을 취소했습니다.") }
        return .done("선택한 \(offers.count)개 공부 계획을 저장했습니다. 공식 시험 및 제출 시각은 변경하지 않았습니다." + (r.message.map { "\n" + $0 } ?? ""))
    }

    // MARK: Weekly load suggestions (주간 학업 부하)

    func weekLoadSuggestions(weekStart: Date) -> [WorkloadPlan.MoveSuggestion] {
        let active = activeTasks
        return WorkloadPlan.suggestions(WorkloadPlan.remaining(active), weekStart: weekStart, now: Date(), blocks: prefs.effectiveBlocks, tasks: active)
    }

    /// ApplyStudyMove ("일정 이동").
    func applyStudyMove(_ move: WorkloadPlan.MoveSuggestion) -> ActionResult {
        let current = Date()
        if move.task.id == focusLockedTaskId || !WorkloadPlan.canApply(move, activeTasks, current, prefs.effectiveBlocks) {
            return .failed("일정이나 공부 가능 시간이 바뀌었어요. 추천을 다시 계산했습니다.")
        }
        captureToday()
        let r = commitTasks(label: "일정 이동") { list in
            guard let i = list.firstIndex(where: { $0.id == move.task.id }) else { return }
            var t = list[i]
            let step = move.step.flatMap { t.step($0.id) }
            PostponementLog.record(&t, step, move.from, move.to, step?.effectiveProgress ?? t.overallProgress, current, reason: "일정 추천 적용", manual: false)
            if let step {
                t.updateStep(step.id) { $0.plannedDate = move.to }
            } else {
                t.plannedDate = move.to
            }
            list[i] = t
            StudyJournal.observe(&list, current)
        }
        if !r.ok { return .failed(r.message ?? "일정을 저장하지 못했습니다.") }
        return .done("'\(move.title)' 예정일을 \(Fmt.md.string(from: move.to))로 변경했어요." + (r.message.map { "\n" + $0 } ?? ""))
    }

    // MARK: AUTO 계획표 (§3.14)

    /// CanGenerate + plan-change and focus-lock guards.
    func canGenerateAutoPlan(_ taskId: String) -> Bool {
        guard let t = task(taskId), canPlanChanges, t.id != focusLockedTaskId else { return false }
        if t.isCompleted || t.archived || t.effectiveKind == TaskKinds.study || t.overallProgress != 0 { return false }
        return t.steps.allSatisfy { $0.effectiveProgress == 0 && !$0.scheduleFixed && $0.plannedStart == nil && $0.plannedEnd == nil }
    }

    /// Default scope text and total minutes of the AUTO dialog.
    func autoPlanDefaults(_ taskId: String) -> (scope: String, total: Int, existing: Bool) {
        guard let t = task(taskId) else { return ("", 180, false) }
        let steps = t.steps
        if !steps.isEmpty {
            return (steps.map { "\($0.title) (\($0.effectiveEstimatedMinutes)분)" }.joined(separator: "\n"), t.totalEstimatedMinutes, true)
        }
        let scope: String
        if t.effectiveKind == TaskKinds.exam {
            scope = "1단계 공부\n2단계 공부\n전체 복습\n오답 점검"
        } else if t.effectiveKind == TaskKinds.project {
            scope = "요구사항 정리\n구현·제작\n검토·수정\n최종 마감"
        } else {
            scope = "자료 확인\n작성\n검토"
        }
        return (scope, t.totalEstimatedMinutes > 0 ? t.totalEstimatedMinutes : 180, false)
    }

    /// Splits the scope into parts (remainder minutes go to the first parts).
    func autoPlanParts(_ taskId: String, scope: String, total: String) -> (parts: [AcademicAssistant.Part]?, error: String) {
        guard let t = task(taskId) else { return (nil, "원본 일정이 변경되었습니다.") }
        var parts: [AcademicAssistant.Part]
        if !t.steps.isEmpty {
            parts = t.steps.map { AcademicAssistant.Part($0.title, $0.effectiveEstimatedMinutes, stepId: $0.id) }
        } else {
            let names = scope.components(separatedBy: CharacterSet.newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard (1...60).contains(names.count), let minutes = Int(total.trimmingCharacters(in: .whitespaces)), minutes >= names.count, minutes <= 60000 else {
                return (nil, "단계 1~60개, 총 예상시간은 단계 개수 이상의 분으로 입력하세요.")
            }
            parts = names.enumerated().map { i, name in
                AcademicAssistant.Part(name, minutes / names.count + (i < minutes % names.count ? 1 : 0))
            }
        }
        if parts.contains(where: { $0.minutes <= 0 || $0.minutes > 1020 }) {
            return (nil, "각 단계에 1~1020분을 배정하세요. 긴 단계는 나눠 주세요.")
        }
        return (parts, "")
    }

    /// AUTO 계획표 preview. Missing titles mean "{name} · 배치 불가".
    func reversePreview(_ taskId: String, parts: [AcademicAssistant.Part], dayBefore: Bool, rest: Bool) -> AcademicAssistant.ReverseResult? {
        guard let t = task(taskId) else { return nil }
        return AcademicAssistant.reverse(t, activeTasks, prefs.effectiveBlocks, parts, now: Date(), dailyGoal: prefs.dailyGoalMinutes,
                                         actual: creditedLookup(), dayBefore: dayBefore, liveEnd: focusReservedUntil, rest: rest, goalFor: prefs.goalFor)
    }

    /// Steps the preview would create (for the before/after comparison).
    func reverseSteps(_ taskId: String, _ result: AcademicAssistant.ReverseResult) -> [TaskStep] {
        let existing = task(taskId)?.steps ?? []
        return result.slots.map { p in
            var step: TaskStep
            if let sid = p.part.stepId, let found = existing.first(where: { $0.id == sid }) {
                step = found
            } else {
                step = TaskStep(title: p.part.title, estimatedMinutes: p.part.minutes)
            }
            step.plannedDate = p.start.startOfDay
            step.plannedStart = Int(p.start.timeOfDaySeconds)
            step.plannedEnd = Int(p.end.timeOfDaySeconds)
            return step
        }
    }

    /// 이 계획으로 저장: recompute, check overlaps, save via CommitTaskDetails.
    func applyReversePlan(_ taskId: String, parts: [AcademicAssistant.Part], dayBefore: Bool, rest: Bool,
                          previewed: AcademicAssistant.ReverseResult, signature: String) -> ActionResult {
        guard let t = task(taskId), canGenerateAutoPlan(taskId), progressLockMessage == nil, ScheduleBatch.signature(t) == signature,
              let again = reversePreview(taskId, parts: parts, dayBefore: dayBefore, rest: rest), again.slots == previewed.slots else {
            return .failed("원본 또는 가능 시간이 바뀌었습니다. 다시 미리보기를 눌러 주세요.")
        }
        let existing = !t.steps.isEmpty
        var draft = t
        draft.steps = reverseSteps(taskId, previewed)
        if !scheduleWarnings(activeTasks.filter { $0.id != taskId } + [draft]).isEmpty {
            return .failed("새 겹침이 생겼습니다. 다시 계산하세요.")
        }
        captureToday()
        guard let original = task(taskId) else { return .failed("원본 일정이 변경되었습니다.") }
        var next = original
        next.steps = draft.steps
        if !existing {
            let today = StudyTime.studyDay(Date())
            var goals = next.dailyGoals
            for i in goals.indices where goals[i].stepId == nil && !goals[i].closed && goals[i].day.startOfDay == today {
                goals[i].creditOnly = true
            }
            next.dailyGoals = goals
        }
        let r = commitTaskDetails(next, isNew: false, previous: original)
        return r.ok ? .done(r.message) : .failed(r.message)
    }

    // MARK: 갑작스러운 일정 · 재계획 (§3.15)

    func replanPreview(title: String, day: Date, start: String, end: String, rest: Bool) -> (preview: ReplanPreview?, message: String) {
        if !canPlanChanges { return (nil, "데이터 복구 또는 결산 복구를 먼저 완료하세요.") }
        let current = Date()
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard day.startOfDay >= current.startOfDay, day.startOfDay <= current.startOfDay.addingDays(30),
              let a = StudyTime.tryClock(start), let b = StudyTime.tryClock(end), a != b, !name.isEmpty else {
            return (nil, "이름과 날짜, 시작/종료 시각을 확인하세요.")
        }
        let from = day.startOfDay.adding(seconds: a)
        let until = StudyTime.endAt(day, a, b)
        if until <= current { return (nil, "이미 지난 시간입니다.") }
        if let live = focusReservedUntil, RecoverySlots.overlaps(from, until, current, live) {
            return (nil, "현재 실행 중인 집중과 겹쳐요. 먼저 세션을 종료하세요.")
        }
        let block = UnavailableBlock(title: name, date: day, startMinute: a / 60, endMinute: b / 60)
        let oldBlocks = prefs.unavailableBlocks
        let blocks = oldBlocks + [block]
        let impacted = ScheduleConflicts.slots(activeTasks).filter { RecoverySlots.overlaps(from, until, $0.start, $0.end) }
        let keys = Set(impacted.filter { !$0.official }.map(\.key))
        let week = PostponementLog.weekStart(current)
        let weeks = max(1, week.daysUntil(day.startOfDay) / 7 + 1)
        let policy = RecoveryPlanner.Policy(extraWeeks: weeks, rest: rest, restMinutes: prefs.scheduleRestMinutes)
        let result = RecoveryPlanner.propose(activeTasks, prefs.withEvents(blocks), now: current, weekStart: week, dailyGoal: prefs.dailyGoalMinutes,
                                             actual: creditedLookup(), liveTaskId: focusLockedTaskId, liveEnd: focusReservedUntil, policy: policy, onlyKeys: keys, goalFor: prefs.goalFor)
        let moved = Set(result.offers.map { $0.source.key })
        let unresolved = impacted.filter { !moved.contains($0.key) }
        return (ReplanPreview(block: block, blocks: blocks, from: from, until: until, impacted: impacted, result: result, policy: policy, unresolved: unresolved, oldBlocks: oldBlocks), "")
    }

    /// 변경 적용: saves the dated block, then the moves (partial failure is reported).
    func applyReplan(_ preview: ReplanPreview, options: ActionOptions = ActionOptions()) -> ActionResult {
        let current = Date()
        let impactedNow = ScheduleConflicts.slots(activeTasks).filter { RecoverySlots.overlaps(preview.from, preview.until, $0.start, $0.end) }
        let liveClash = focusReservedUntil.map { RecoverySlots.overlaps(preview.from, preview.until, current, $0) } ?? false
        if !canPlanChanges || preview.until <= current || prefs.unavailableBlocks != preview.oldBlocks || impactedNow != preview.impacted || liveClash {
            return .failed("일정이 바뀌었습니다. 다시 계산하세요.")
        }
        if !preview.result.offers.isEmpty,
           let error = RecoveryPlanner.validate(preview.result.offers, activeTasks, prefs.withEvents(preview.blocks), now: current, dailyGoal: prefs.dailyGoalMinutes,
                                                actual: creditedLookup(), liveTaskId: focusLockedTaskId, liveEnd: focusReservedUntil, policy: preview.policy, goalFor: prefs.goalFor) {
            return .failed(error)
        }
        if !preview.unresolved.isEmpty && !options.confirmed.contains(.unresolvedReplan) {
            return .needsConfirmation(ConfirmationRequest(kind: .unresolvedReplan, title: "겹침 확인",
                                                          message: "직접 확인이 필요한 일정 \(preview.unresolved.count)개가 남습니다. 그래도 공부 불가 시간을 저장할까요?", cancelMessage: ""))
        }
        let previous = prefs.unavailableBlocks
        prefs.unavailableBlocks = preview.blocks
        if let error = savePrefsQuietly() {
            prefs.unavailableBlocks = previous
            return .failed(error)
        }
        if !preview.result.offers.isEmpty {
            let applied = applyRecoveryPlan(preview.result.offers, policy: preview.policy)
            if !applied.succeeded {
                return .failed("공부 불가 시간은 저장했지만 공부 계획 이동은 실패했습니다. 주간 시간표에서 직접 옮기거나 공부 불가 시간을 수정하세요.\n" + applied.message)
            }
            return applied
        }
        return .done("")
    }

    // MARK: 일정 이동 · 시간 선택 (§3.18)

    /// Source of a movable plan, or nil ("완료·고정·집중 중이거나 시간이 미정인 항목은 …").
    func moveSource(taskId: String, stepId: String?) -> RecoveryPlanner.Source? {
        guard let source = RecoveryPlanner.sources(activeTasks, includeLife: true).first(where: { $0.task.id == taskId && $0.step?.id == stepId }) else { return nil }
        if source.remaining <= 0 || source.fixed || taskId == focusLockedTaskId { return nil }
        return source
    }

    /// Cell check of the move-time grid.
    func moveCheck(_ source: RecoveryPlanner.Source, at: Date, minutes: Int, rest: Bool) -> MovePlanner.Check {
        let current = Date()
        let reservations = ScheduleConflicts.slots(tasks, includeCompleted: true, calendarHistory: true).filter { !$0.completed || $0.end > current }
        let unavailable = AvailabilityOccurrences.between(prefs.effectiveBlocks, at.startOfDay.addingDays(-1), at.startOfDay.addingDays(2))
        return MovePlanner.available(source, at, minutes, now: current, reservations: reservations, unavailable: unavailable, rest: rest,
                                     liveEnd: focusReservedUntil, liveTaskId: focusLockedTaskId, restMinutes: prefs.scheduleRestMinutes)
    }

    // MARK: 공부 불가 시간 (§3.16)

    /// Builds a block from the dialog fields. mode: "매일 반복" / "매주 선택 요일" / "특정 날짜".
    static func makeUnavailableBlock(title: String, mode: String, days: [Int], date: Date?, start: String, end: String, allDay: Bool) -> (block: UnavailableBlock?, error: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return (nil, "일정 이름을 입력하세요.") }
        var startMinute = 0
        var endMinute = 1440
        if !allDay {
            let endText = end.trimmingCharacters(in: .whitespaces)
            guard let a = StudyTime.tryClock(start) else { return (nil, "시작·종료 시간을 HH:mm 형식으로 입력하세요. 같은 시각은 하루 종일 옵션을 사용하세요.") }
            let endValue: Int?
            if endText == "24:00" {
                endValue = 1440 * 60
            } else {
                endValue = StudyTime.tryClock(endText)
            }
            guard let b = endValue, a != b else { return (nil, "시작·종료 시간을 HH:mm 형식으로 입력하세요. 같은 시각은 하루 종일 옵션을 사용하세요.") }
            startMinute = a / 60
            endMinute = b / 60
        }
        if mode == "특정 날짜" {
            guard let date else { return (nil, "적용할 날짜 또는 요일을 선택하세요.") }
            return (UnavailableBlock(title: name, date: date, startMinute: startMinute, endMinute: endMinute), "")
        }
        let list = mode == "매일 반복" ? Array(0...6) : days
        if list.isEmpty { return (nil, "적용할 날짜 또는 요일을 선택하세요.") }
        return (UnavailableBlock(title: name, days: list, startMinute: startMinute, endMinute: endMinute), "")
    }

    /// 저장: conflict warning with the new blocks, then save ("저장을 취소했습니다.").
    func saveUnavailableBlocks(_ blocks: [UnavailableBlock], options: ActionOptions = ActionOptions()) -> ActionResult {
        if let blocked = confirmScheduleWarnings(activeTasks, blocks: blocks, options: options, cancelMessage: "저장을 취소했습니다.") {
            return blocked
        }
        let previous = prefs.unavailableBlocks
        prefs.unavailableBlocks = blocks.filter(\.isValid)
        if let error = savePrefsQuietly() {
            prefs.unavailableBlocks = previous
            return .failed(error)
        }
        return .done("")
    }

    /// One-off later bedtime (sleep override preview); apply with `saveUnavailableBlocks`.
    func delaySleep(until bedtime: Date) -> StudyAvailability.BedtimeChange {
        StudyAvailability.delaySleep(prefs.unavailableBlocks, Date(), bedtime)
    }

    // MARK: Academic profile (학기 · 방학 · 이벤트 · 시험기간)

    func saveAcademicPeriods(_ periods: [AcademicPeriod], activeTermId: String?) -> String? {
        let previous = prefs
        prefs.academicPeriods = periods.filter(\.isValid)
        prefs.activeTermId = periods.contains(where: { $0.id == activeTermId }) ? activeTermId : nil
        if let error = savePrefsQuietly() {
            prefs = previous
            return error
        }
        return nil
    }

    func saveAcademicEvents(_ events: [AcademicEvent], options: ActionOptions = ActionOptions()) -> ActionResult {
        var preview = prefs
        preview.academicEvents = events.filter(\.isValid)
        let newBlocks = preview.effectiveBlocks
        let liveKey = focus?.taskId.map { ScheduleConflicts.key($0, focus?.stepId) }
        let conflicts = ScheduleConflicts.newConflicts(activeTasks, activeTasks, prefs.effectiveBlocks, newBlocks, now: Date(), liveEnd: focusReservedUntil, liveKey: liveKey)
        if !conflicts.isEmpty && !options.confirmed.contains(.conflicts) {
            return .needsConfirmation(ConfirmationRequest(kind: .conflicts, title: "일정 시간이 겹칩니다", message: "겹치는 시간 \(conflicts.count)건", conflicts: conflicts, cancelMessage: "저장을 취소했습니다."))
        }
        let previous = prefs
        prefs.academicEvents = preview.academicEvents
        if let error = savePrefsQuietly() {
            prefs = previous
            return .failed(error)
        }
        return .done("")
    }

    func setExamPeriod(enabled: Bool, start: Date?, end: Date?) -> String? {
        prefs.examPeriodEnabled = enabled
        prefs.examPeriodStart = start?.startOfDay
        prefs.examPeriodEnd = end?.startOfDay
        return savePrefsQuietly()
    }

    var currentPeriod: AcademicPeriod? { AcademicProfile.period(prefs, Date()) }

    var examMode: Bool { AcademicProfile.examMode(prefs, Date()) }

    // MARK: Subjects (과목별 공부목표 · 별칭)

    /// Known subjects (SubjectRecognition.Names).
    var subjects: [String] {
        SubjectRecognition.names(tasks, prefs)
    }

    func subjectGoals(on day: Date = Date()) -> [String: Int] {
        prefs.goalsOn(day)
    }

    /// 과목별 목표 설정: 0 removes, valid range 0~1440.
    func setSubjectGoals(_ goals: [String: Int], on day: Date = Date()) -> String? {
        if goals.values.contains(where: { $0 < 0 || $0 > 1440 }) { return "0~1440분으로 입력하세요." }
        let previous = prefs
        prefs.setGoalsOn(day, goals.filter { $0.value > 0 })
        if let error = savePrefsQuietly() {
            prefs = previous
            return error
        }
        return nil
    }

    /// 과목 및 별칭 등록 (empty alias = the name itself).
    func setAlias(alias aliasIn: String, subject subjectIn: String, options: ActionOptions = ActionOptions()) -> ActionResult {
        let subject = subjectIn.trimmingCharacters(in: .whitespacesAndNewlines)
        if subject.isEmpty { return .failed("과목 이름을 입력하세요.") }
        let aliasText = aliasIn.trimmingCharacters(in: .whitespacesAndNewlines)
        let alias = aliasText.isEmpty ? subject : aliasText
        var aliases = prefs.subjectAliases
        if let existing = aliases[alias], existing != subject, !options.confirmed.contains(.overwriteAlias) {
            return .needsConfirmation(ConfirmationRequest(kind: .overwriteAlias, title: "확인", message: "기존 별칭을 변경할까요?", cancelMessage: ""))
        }
        aliases[alias] = subject
        let previous = prefs.subjectAliases
        prefs.subjectAliases = aliases
        if let error = savePrefsQuietly() {
            prefs.subjectAliases = previous
            return .failed(error)
        }
        return .done("저장했습니다.")
    }

    func removeAlias(_ alias: String) {
        var aliases = prefs.subjectAliases
        aliases[alias] = nil
        prefs.subjectAliases = aliases
        savePrefs()
    }

    /// Credited minutes per subject in [from, to] (study days), optionally one term.
    func subjectTotals(from: Date, to: Date, term: AcademicPeriod? = nil) -> [String: Int] {
        SubjectStudyTotals.aggregate(tasks, from: from, to: to, term: term)
    }

    func recognizeSubject(_ title: String) -> SubjectRecognition.Match {
        SubjectRecognition.recognize(title, subjects: subjects, aliases: prefs.subjectAliases)
    }

    // MARK: Personalization (§3.22)

    func personalizationEntries() -> [Personalization.Entry] {
        Personalization.entries(tasks, prefs)
    }

    func personalizationEstimates() -> [Personalization.Estimate] {
        Personalization.learn(tasks, prefs, StudyTime.studyDay(Date()))
    }

    func excludePersonalization(_ key: String) {
        var list = prefs.personalizationExcluded
        if !list.contains(key) { list.append(key) }
        prefs.personalizationExcluded = list
        savePrefs()
    }

    /// 제외한 추천 다시 표시.
    func clearPersonalizationExclusions() {
        prefs.personalizationExcluded = []
        savePrefs()
    }

    /// 개인화 기억 초기화 (study records are kept).
    func resetPersonalization() {
        prefs.personalizationResetAt = Date()
        savePrefs()
    }

    /// Life (생활) suggestion for a new title.
    func lifeSuggestion(_ title: String) -> Bool? {
        LifeClassification.suggest(tasks, title)
    }
}

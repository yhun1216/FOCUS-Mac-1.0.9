import SwiftUI
import FocusCore

// Focus timer engine, focus records, crash recovery and coach messages
// (MainWindow.Focus.cs, §1.14–1.15).
extension AppModel {
    // MARK: State

    /// A focus or break phase is running, or focus is paused.
    var focusActive: Bool {
        guard let f = focus else { return false }
        return f.phaseEnd != nil || f.pausedRemaining != nil
    }

    /// A study segment is being recorded.
    var isStudying: Bool { focus?.segmentStart != nil }

    /// Task locked against deletion/time edits while focus is active.
    var focusLockedTaskId: String? { focusActive ? focus?.taskId : nil }

    /// End of the running study segment (reserved in conflict checks).
    var focusReservedUntil: Date? {
        guard isStudying, let f = focus else { return nil }
        return f.pomodoro ? f.phaseEnd : now.addingMinutes(1)
    }

    var liveFocusStart: Date? { focus?.segmentStart }

    /// "자유 집중" when no task.
    var focusTarget: String { focus?.title ?? "자유 집중" }

    /// Widget button: "정지 MM:SS" / "집중 MM:SS" / "휴식 MM:SS" / "집중".
    var focusButtonText: String {
        guard let f = focus else { return "집중" }
        if !f.pomodoro { return (f.isPaused ? "정지 " : "집중 ") + stopwatchText(f) }
        if let remaining = f.pausedRemaining { return "정지 " + DisplayRules.countdown(remaining) }
        if let end = f.phaseEnd { return (f.onBreak ? "휴식 " : "집중 ") + DisplayRules.countdown(end.timeIntervalSince(now)) }
        return "집중"
    }

    /// FocusLabel: "일시정지 MM:SS" / "{집중|휴식} MM:SS · {title}" / "집중 타이머".
    var focusLabel: String {
        guard let f = focus else { return "집중 타이머" }
        if !f.pomodoro { return "스톱워치 · " + f.title }
        if let remaining = f.pausedRemaining { return "일시정지 " + DisplayRules.countdown(remaining) }
        if let end = f.phaseEnd { return (f.onBreak ? "휴식 " : "집중 ") + DisplayRules.countdown(end.timeIntervalSince(now)) + " · " + f.title }
        return "집중 타이머"
    }

    /// FocusCountdown text (paused, running, or the configured focus length).
    private func stopwatchText(_ f: FocusSession) -> String {
        let remaining = f.pausedRemaining ?? f.phaseEnd?.timeIntervalSince(now) ?? 0
        return DisplayRules.countdown(max(0, Double(f.minutesAtStart) * 60 - remaining))
    }

    var focusCountdown: String {
        if let f = focus, !f.pomodoro { return stopwatchText(f) }
        if let remaining = focus?.pausedRemaining { return DisplayRules.countdown(remaining) }
        if let end = focus?.phaseEnd { return DisplayRules.countdown(end.timeIntervalSince(now)) }
        return DisplayRules.countdown(Double(prefs.focusMinutes) * 60)
    }

    /// FocusProgress 0…1 of the focus phase (0 on break).
    var focusProgress: Double {
        guard let f = focus, !f.onBreak, focusActive else { return 0 }
        let left: Double
        if let remaining = f.pausedRemaining {
            left = remaining
        } else {
            left = max(0, (f.phaseEnd ?? now).timeIntervalSince(now))
        }
        return min(1, max(0, 1 - left / max(1, Double(f.minutesAtStart) * 60)))
    }

    /// Seconds shown on the timer (legacy views).
    var focusDisplaySeconds: Int {
        if let f = focus, !f.pomodoro {
            let remaining = f.pausedRemaining ?? f.phaseEnd?.timeIntervalSince(now) ?? 0
            return max(0, Int((Double(f.minutesAtStart) * 60 - remaining).rounded(.down)))
        }
        if let remaining = focus?.pausedRemaining { return Int(remaining.rounded(.up)) }
        if let end = focus?.phaseEnd { return max(0, Int(end.timeIntervalSince(now).rounded(.up))) }
        return prefs.focusMinutes * 60
    }

    /// Minutes of the running segment (legacy views).
    var runningFocusMinutes: Int {
        guard let s = focus?.segmentStart else { return 0 }
        return max(0, Int(now.timeIntervalSince(s) / 60))
    }

    /// Timer minutes of today's study day including the live segment (FocusMetrics.Actual).
    var todayFocusMinutes: Int {
        FocusMetrics.actual(prefs, todayStudyDay, live: liveFocusStart, now: now)
    }

    /// Credited study minutes today (StudyJournal).
    var todayPlanMinutes: Int {
        StudyJournal.credited(tasks, todayStudyDay)
    }

    private var monotonicNow: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func uncertainFocusGap(_ now: Date) -> Bool {
        guard let last = lastFocusTick else { return false }
        return PendingFocusSegment.uncertainGap(last, now, monotonicNow - lastFocusStamp)
    }

    private func focusErrorText(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    // MARK: Crash recovery (focus-recovery.json)

    /// RecoverPendingFocus: turns a pending checkpoint into a record.
    func recoverPendingFocus() -> (ok: Bool, message: String) {
        do {
            guard let pending = try focusJournal.read() else {
                focusRecoveryStatus = ""
                return (true, "")
            }
            if !store.prefsLoaded {
                throw StoreError.invalid("설정 읽기에 실패해 설정 저장을 중지했습니다.")
            }
            if prefs.focusRecords.contains(where: { $0.id == pending.id }) || !pending.hasStudy {
                try focusJournal.clear(pending.id)
                focusRecoveryStatus = ""
                return (true, "")
            }
            let added = addFocusRecord(start: pending.start, end: pending.observedUntil, subject: pending.subject, title: pending.title,
                                       manual: false, taskId: pending.taskId, stepId: pending.stepId, recordId: pending.id)
            if !added.ok { throw StoreError.invalid(added.message) }
            try focusJournal.clear(pending.id)
            focusRecoveryStatus = ""
            let message = "이전 집중 기록 \(Fmt.monthDayTimeSeconds.string(from: pending.start)) ~ \(Fmt.timeSeconds.string(from: pending.observedUntil))을 복구했습니다. 종료 후의 시간은 포함하지 않았습니다. 집중 세션에서 수정할 수 있습니다."
            return (true, message)
        } catch {
            let message = "집중 기록 복구 보류: " + focusErrorText(error) + "\n기존 기록과 복구 파일을 보존했습니다. 시간·기록 충돌을 확인한 뒤 다시 시작하면 복구를 재시도합니다."
            focusRecoveryStatus = message
            return (false, message)
        }
    }

    /// RetryFocusRecovery.
    func retryFocusRecovery() {
        if isStudying { return }
        let r = recoverPendingFocus()
        if !r.ok || !r.message.isEmpty {
            notify(r.message)
        } else {
            notify("보류 중인 집중 기록이 없습니다.")
        }
    }

    /// PreserveFocusRecovery (UI asks "복구 파일 보존" first).
    func preserveFocusRecovery() -> ActionResult {
        if isStudying { return .failed("집중 세션을 먼저 일시정지 또는 종료하세요.") }
        do {
            let archived = try focusJournal.archive()
            focusRecoveryStatus = ""
            guard let archive = archived else { return .done("보류 파일이 없습니다.") }
            return .done("복구 원본을 보존했습니다.\n" + archive.path)
        } catch {
            return .failed("원본 보존에 실패했습니다. 파일을 변경하지 않았습니다. " + focusErrorText(error))
        }
    }

    /// Legacy banner buttons.
    func saveRecoveredFocus() {
        recoveredFocus = nil
        retryFocusRecovery()
    }

    func discardRecoveredFocus() {
        recoveredFocus = nil
    }

    // MARK: Segments

    private func beginFocusSegment(_ start: Date, remaining: TimeInterval) -> Bool {
        guard let f = focus else { return false }
        if !store.prefsLoaded {
            notify("설정 읽기에 실패해 설정 저장을 중지했습니다.")
            return false
        }
        let recovery = recoverPendingFocus()
        if !recovery.ok {
            notify(recovery.message)
            return false
        }
        if !recovery.message.isEmpty { notify(recovery.message) }
        let checkpoint = PendingFocusSegment(id: newId(), start: start, targetEnd: start.addingTimeInterval(remaining), observedUntil: start,
                                             subject: f.subject, title: f.title, taskId: f.taskId, stepId: f.stepId)
        do {
            try focusJournal.write(checkpoint)
        } catch {
            focusRecoveryStatus = "집중 기록 안전 저장 실패: " + focusErrorText(error)
            notify(focusRecoveryStatus)
            return false
        }
        activeCheckpoint = checkpoint
        checkpointWarning = false
        var next = f
        next.segmentStart = start
        next.phaseEnd = checkpoint.targetEnd
        focus = next
        lastFocusTick = start
        lastFocusStamp = monotonicNow
        return true
    }

    private func checkpointFocus(_ at: Date, force: Bool = false) {
        guard let previous = activeCheckpoint else { return }
        let next = previous.observe(at)
        if !force && next.observedUntil.timeIntervalSince(previous.observedUntil) < 10 { return }
        do {
            try focusJournal.write(next)
            activeCheckpoint = next
            checkpointWarning = false
            focusRecoveryStatus = ""
        } catch {
            focusRecoveryStatus = "집중 복구 기록 저장 지연: " + focusErrorText(error)
            if !checkpointWarning {
                checkpointWarning = true
                notify(focusRecoveryStatus)
            }
        }
    }

    /// RecordFocusSegment: writes the verified part of the running segment.
    @discardableResult
    private func recordFocusSegment(_ endIn: Date) -> Bool {
        guard var f = focus, f.segmentStart != nil else { return true }
        f.segmentStart = nil
        focus = f
        var end = endIn
        if let observed = lastFocusTick, end.timeIntervalSince(observed) > 15 { end = observed }
        checkpointFocus(end, force: true)
        guard let checkpoint = activeCheckpoint else {
            notify("집중 복구 기록을 확인하지 못했습니다.")
            return false
        }
        activeCheckpoint = nil
        let finalSegment = checkpoint.observe(end)
        if finalSegment.hasStudy {
            let added = addFocusRecord(start: finalSegment.start, end: finalSegment.observedUntil, subject: finalSegment.subject, title: finalSegment.title,
                                       manual: false, taskId: finalSegment.taskId, stepId: finalSegment.stepId, recordId: finalSegment.id)
            if !added.ok {
                focusRecoveryStatus = "집중 기록 저장 보류: " + added.message + "\n복구 파일을 보존했습니다."
                notify(focusRecoveryStatus)
                return false
            }
        }
        do {
            try focusJournal.clear(finalSegment.id)
            focusRecoveryStatus = ""
        } catch {
            focusRecoveryStatus = "기록은 저장했지만 복구 파일 정리에 실패했습니다: " + focusErrorText(error)
            notify(focusRecoveryStatus)
        }
        return true
    }

    // MARK: Controls

    /// StartFocus: pomodoro focus on a task, a step, or 자유 집중 (taskId nil).
    @discardableResult
    func startFocus(taskId: String?, stepId: String? = nil, stopwatch: Bool = false, duration: Int? = nil) -> ActionResult {
        let task = self.task(taskId)
        if let task, !task.countsAsStudy {
            return .failed("생활 일정은 공부 집중 기록에 포함하지 않습니다.")
        }
        if focusActive {
            notify("현재 세션을 먼저 종료하거나 재개하세요.")
            return .failed("")
        }
        if taskId != nil {
            var valid = false
            if let task, !task.archived, !task.isCompleted {
                if let stepId {
                    if let step = task.step(stepId), step.effectiveProgress < 100 { valid = true }
                } else {
                    valid = true
                }
            }
            if !valid {
                notify("현재 선택한 공부 일정을 다시 확인하세요.")
                return .failed("")
            }
        }
        let minutes = stopwatch ? 1440 : min(120, max(1, duration ?? prefs.focusMinutes))
        let previous = focus
        focus = FocusSession(taskId: task?.id, stepId: stepId, title: task?.title ?? "자유 집중", subject: task?.subject ?? "", minutesAtStart: minutes, pomodoro: !stopwatch)
        if !beginFocusSegment(Date(), remaining: Double(minutes) * 60) {
            focus = previous
            return .failed("")
        }
        tickFocus(Date())
        return .done("")
    }

    /// Legacy signature used by the phase-1 views (pomodoro flag ignored, like Windows).
    func startFocus(row: PlanRow?, pomodoro: Bool) {
        _ = startFocus(taskId: row?.task.id, stepId: row?.step?.id)
    }

    func pauseFocus() {
        guard var f = focus, let end = f.phaseEnd, !f.onBreak else { return }
        let current = Date()
        if current >= end || uncertainFocusGap(current) {
            tickFocus(current)
            return
        }
        f.pausedRemaining = end.timeIntervalSince(current)
        f.phaseEnd = nil
        focus = f
        recordFocusSegment(current)
        tickFocus(current)
    }

    func resumeFocus() {
        guard let remaining = focus?.pausedRemaining else { return }
        if !beginFocusSegment(Date(), remaining: remaining) { return }
        focus?.pausedRemaining = nil
        tickFocus(Date())
    }

    /// StopFocus: records up to now (or the phase end / last verified tick).
    func stopFocus() {
        let memoId = focus?.taskId
        let wasStudy = focus?.onBreak == false
        let current = Date()
        var observedEnd = current
        if let end = focus?.phaseEnd, end < current { observedEnd = end }
        if let last = lastFocusTick, uncertainFocusGap(current) {
            if let target = focus?.phaseEnd, target < last {
                observedEnd = target
            } else {
                observedEnd = last
            }
        }
        let saved = recordFocusSegment(observedEnd)
        if saved && wasStudy, let memoId, let task = task(memoId), !task.archived { focusMemoTask = task }
        focus = nil
        lastFocusTick = nil
        tickFocus(current)
    }

    /// One-second focus tick: sleep/clock-jump detection, checkpoints, phase changes.
    func tickFocus(_ current: Date) {
        if let f = focus, let start = f.segmentStart, let last = lastFocusTick, let target = f.phaseEnd, uncertainFocusGap(current) {
            var validEnd = last < target ? last : target
            if validEnd < start { validEnd = start }
            recordFocusSegment(validEnd)
            focus?.pausedRemaining = target > validEnd ? target.timeIntervalSince(validEnd) : 1
            focus?.phaseEnd = nil
            notify("절전 또는 시간 변경 감지 · 확인된 구간까지만 기록하고 일시정지했습니다.")
        }
        lastFocusTick = current
        lastFocusStamp = monotonicNow
        if isStudying { checkpointFocus(current) }
        if let f = focus, !f.pomodoro, let end = f.phaseEnd, f.segmentStart != nil {
            let elapsed = Double(f.minutesAtStart) * 60 - end.timeIntervalSince(current)
            if elapsed >= f.nextLongPause {
                focus?.nextLongPause = f.nextLongPause + 3 * 3600
                pauseFocus()
                notify("3시간 집중했어요. 잠시 쉬고 다시 시작하세요.")
                return
            }
            if elapsed >= 2 * 3600 && !f.warnedLongFocus {
                focus?.warnedLongFocus = true
                notify("2시간 이상 집중 중이에요. 잠깐 쉬어 가세요.")
            }
        }
        guard let f = focus, let end = f.phaseEnd, current >= end else { return }
        if !f.onBreak {
            if !f.pomodoro { stopFocus(); notify("스톱워치 최대 기록 시간(24시간)에 도달했습니다."); return }
            if recordFocusSegment(end) {
                if let id = f.taskId, let i = tasks.firstIndex(where: { $0.id == id }) {
                    tasks[i].focusSessions += 1
                    let saved = store.saveTasksResult(tasks)
                    if !saved.committed, let j = tasks.firstIndex(where: { $0.id == id }) {
                        tasks[j].focusSessions -= 1
                    }
                    if let message = saved.message { notify(message) }
                } else {
                    prefs.freeFocusSessions += 1
                    if let error = savePrefsQuietly() {
                        prefs.freeFocusSessions -= 1
                        notify(error)
                    }
                }
                notify("집중 완료! 휴식 시간입니다.")
            }
            focus?.onBreak = true
            focus?.phaseEnd = current.addingMinutes(prefs.breakMinutes)
        } else {
            focus = nil
            notify("휴식 완료! 다음 집중을 시작할 수 있어요.")
        }
    }

    // MARK: Records (집중 세션 / 공부 기록)

    /// AddFocusRecord: manual entry or a recorded segment.
    @discardableResult
    func addFocusRecord(start: Date, end: Date, subject: String, title: String, manual: Bool, taskId: String? = nil, stepId: String? = nil, recordId: String? = nil) -> (ok: Bool, message: String) {
        if end <= start || end > Date().addingTimeInterval(1) || end.timeIntervalSince(start) > 86400 {
            return (false, "공부 시작·종료 시각을 확인하세요.")
        }
        let records = prefs.focusRecords
        let liveOverlap = manual && (focus?.segmentStart.map { $0 < end } ?? false)
        if records.contains(where: { $0.start < end && $0.end > start }) || liveOverlap {
            return (false, "이미 기록된 공부시간과 겹칩니다.")
        }
        let record = FocusRecord(id: recordId ?? newId(), taskId: taskId, stepId: stepId, start: start, end: end,
                                 title: title.trimmingCharacters(in: .whitespacesAndNewlines), subject: subject.trimmingCharacters(in: .whitespacesAndNewlines), manual: manual)
        let previous = prefs
        var p = prefs
        p.focusRecords = records + [record]
        FocusMetrics.adjustLegacyTotal(&p, record, 1)
        prefs = p
        if let error = savePrefsQuietly() {
            prefs = previous
            return (false, error)
        }
        return (true, "")
    }

    /// EditFocusRecord.
    func editFocusRecord(_ id: String, start: Date, end: Date, subject: String, title: String) -> ActionResult {
        var records = prefs.focusRecords
        guard let i = records.firstIndex(where: { $0.id == id }), end > start, end <= Date(), end.timeIntervalSince(start) <= 86400 else {
            return .failed("기록 시간 범위를 확인하세요.")
        }
        let overlaps = records.enumerated().contains { $0.offset != i && $0.element.start < end && $0.element.end > start }
        if overlaps || (focus?.segmentStart.map { $0 < end } ?? false) {
            return .failed("다른 공부 기록과 겹칩니다.")
        }
        let previous = prefs
        var p = prefs
        FocusMetrics.adjustLegacyTotal(&p, records[i], -1)
        records[i].start = start
        records[i].end = end
        records[i].subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        records[i].title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        FocusMetrics.adjustLegacyTotal(&p, records[i], 1)
        p.focusRecords = records
        prefs = p
        if let error = savePrefsQuietly() {
            prefs = previous
            return .failed(error)
        }
        return .done("")
    }

    /// DeleteFocusRecord (clears a matching committed checkpoint first).
    func deleteFocusRecord(_ id: String) {
        do {
            if let pending = try focusJournal.read(), pending.id == id {
                try focusJournal.clear(id)
            }
        } catch {
            notify("집중 복구 파일을 정리한 뒤 삭제할 수 있습니다: " + focusErrorText(error))
            return
        }
        var records = prefs.focusRecords
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        let previous = prefs
        var p = prefs
        let record = records.remove(at: i)
        p.focusRecords = records
        FocusMetrics.adjustLegacyTotal(&p, record, -1)
        prefs = p
        if let error = savePrefsQuietly() {
            prefs = previous
            notify(error)
        }
    }

    /// Legacy names used by the phase-1 focus view.
    func addManualRecord(title: String, subject: String, start: Date, minutes: Int) {
        let r = addFocusRecord(start: start, end: start.addingMinutes(minutes), subject: subject, title: title, manual: true)
        if !r.ok { notify(r.message) }
    }

    func deleteRecord(_ id: String) {
        deleteFocusRecord(id)
    }

    // MARK: Coach (§1.15)

    /// Current coach text (off text when disabled).
    var coachMessage: String {
        prefs.coachEnabled ? coachText : "공부 피드백이 꺼져 있습니다."
    }

    func refreshCoachIfEmpty() {
        if !prefs.coachEnabled {
            coachText = "공부 피드백이 꺼져 있습니다."
            return
        }
        if lastCoachMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let result = FocusMetrics.result(tasks, prefs, StudyTime.studyDay(Date()))
            if result.total == 0 && result.actual == 0 {
                lastCoachMessage = "예정된 공부 계획을 확인하고 한 단계부터 시작하세요."
            } else {
                var recent = prefs.coachRecentMessages
                lastCoachMessage = CoachMessages.choose(Double(result.score) / 100, history: &recent)
                prefs.coachRecentMessages = recent
            }
        }
        coachText = lastCoachMessage
    }

    /// CoachModeChanged: call after toggling 공부 피드백 or changing its interval.
    func coachModeChanged() {
        let current = Date()
        lastCoachHour = current
        lastCoachMessage = ""
        coachCreditDay = StudyTime.studyDay(current)
        coachCredit = StudyJournal.credited(tasks, coachCreditDay)
        coachExpected = tasks.flatMap { $0.dailyGoals }.filter { $0.day.startOfDay == coachCreditDay }.reduce(0) { $0 + StudyAnalytics.expected($1) }
        refreshCoachIfEmpty()
        savePrefs()
    }

    /// TickCoach (once per minute).
    func tickCoach(_ current: Date) {
        if !prefs.coachEnabled {
            coachText = "공부 피드백이 꺼져 있습니다."
            return
        }
        let day = StudyTime.studyDay(current)
        let credited = StudyJournal.credited(tasks, day)
        let expected = tasks.flatMap { $0.dailyGoals }.filter { $0.day.startOfDay == day }.reduce(0) { $0 + StudyAnalytics.expected($1) }
        let minute = current.timeOfDayMinutes
        let inBlock = StudyAvailability.slices(prefs.effectiveBlocks, current.startOfDay).contains { Double($0.start) <= minute && Double($0.end) > minute }
        let ended = prefs.lastStudyEnded.map { StudyTime.studyDay($0) == day } ?? false
        let protectedTime = (focus?.onBreak ?? false) || (focus?.isPaused ?? false) || ended || inBlock
        let interval = Double(prefs.coachIntervalMinutes)
        if protectedTime || lastCoachHour == nil || coachCreditDay != day || current.timeIntervalSince(lastCoachHour ?? current) / 60 > interval + 5 {
            lastCoachHour = current
            coachCreditDay = day
            coachCredit = credited
            coachExpected = expected
            if !protectedTime {
                lastCoachMessage = ""
                refreshCoachIfEmpty()
            }
            return
        }
        guard let windowStart = lastCoachHour else { return }
        if current.timeIntervalSince(lastCoachSent) / 60 < 5 || current.timeIntervalSince(windowStart) / 60 < interval { return }
        lastCoachHour = current
        let gained = max(0, credited - coachCredit)
        let workGained = max(0, expected - coachExpected)
        coachCredit = credited
        coachExpected = expected
        let planned = FocusMetrics.plannedMinutes(activeTasks, prefs, windowStart, current)
        if planned < 10 { return }
        let timerMinutes = FocusMetrics.recordedMinutes(prefs, liveFocusStart, windowStart, current)
        let evidence = max(Double(workGained), timerMinutes)
        var feedback: String
        if evidence <= 0 {
            feedback = "공부 기록이 아직 확인되지 않습니다. 오프라인 공부를 했다면 진행률을 기록하거나 다음 계획을 확인하세요."
        } else {
            var recent = prefs.coachRecentMessages
            feedback = CoachMessages.choose(evidence / planned, previous: lastCoachMessage, history: &recent)
            prefs.coachRecentMessages = recent
        }
        feedback += "\n최근 구간 · 예정 \(Int(planned.rounded()))분 / 새 공부시간 \(gained)분 · 타이머 \(Int(timerMinutes.rounded()))분 (별도)"
        lastCoachMessage = feedback
        lastCoachSent = current
        coachText = feedback
        savePrefs()
    }
}

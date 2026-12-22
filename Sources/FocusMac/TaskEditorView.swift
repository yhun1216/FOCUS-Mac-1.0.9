import SwiftUI
import AppKit
import FocusCore

// 할 일 상세 설정 / 할 일 수정 / "{kind} 세부 계획" (inv-widget §3.7, ExtraWindows.Details.cs).

/// Legacy entry point kept for callers that still present `TaskEditorView(request:)`.
struct TaskEditorView: View {
    var request: EditRequest

    var body: some View {
        DetailsDialog(request: request, focusPlans: false)
    }
}

/// One step card being edited (minuteDraft / startDraft / endDraft / progressDraft in Windows).
struct SchedStepDraft: Identifiable {
    var id: String
    /// Stored step (nil for a step added in this dialog).
    var original: TaskStep?
    /// Base copy that keeps every raw field.
    var step: TaskStep
    var title: String
    var date: Date?
    /// Minutes typed while no clock time is set (manualDraft).
    var manualText: String
    var start: Int?
    var end: Int?
    var fixed: Bool
    var progressText: String

    init(existing s: TaskStep) {
        id = s.id
        original = s
        step = s
        title = s.title
        date = s.plannedDate
        manualText = s.effectiveEstimatedMinutes > 0 ? String(s.effectiveEstimatedMinutes) : ""
        start = s.plannedStart.map { $0 / 60 }
        end = s.plannedEnd.map { $0 / 60 }
        fixed = s.scheduleFixed
        progressText = String(s.effectiveProgress)
    }

    init(new s: TaskStep) {
        id = s.id
        original = nil
        step = s
        title = s.title
        date = s.plannedDate
        manualText = String(s.estimatedMinutes)
        start = nil
        end = nil
        fixed = false
        progressText = "0"
    }

    static func placeholder(_ id: String) -> SchedStepDraft {
        var s = TaskStep(title: "")
        s.id = id
        return SchedStepDraft(new: s)
    }

    /// Either clock box has text: minutes become read-only and auto-filled.
    var fixedTime: Bool { start != nil || end != nil }

    var clock: StudyTimeEdit? {
        guard let s = start, let e = end, let m = StudyTime.duration(s * 60, e * 60) else { return nil }
        return StudyTimeEdit(start: s * 60, end: e * 60, minutes: m)
    }

    var originalTime: Bool {
        guard let c = clock, let o = original else { return false }
        return c.start == o.plannedStart && c.end == o.plannedEnd
    }

    /// Text of the 예상 시간 (분) box.
    var minutesText: String {
        if fixedTime {
            guard let c = clock else { return "" }
            if originalTime, let o = original { return String(o.effectiveEstimatedMinutes) }
            return String(c.minutes)
        }
        return manualText
    }

    var progress: Int? {
        guard let p = Int(progressText.trimmingCharacters(in: .whitespaces)), p >= 0, p <= 100 else { return nil }
        return p
    }

    var effectiveProgress: Int {
        progress ?? step.effectiveProgress
    }

    var timeHint: String {
        if fixedTime {
            guard let c = clock else { return "시작·종료 시각 확인" }
            let total = originalTime ? (original?.effectiveEstimatedMinutes ?? c.minutes) : c.minutes
            var text = "배정 \(WorkloadPlan.duration(c.minutes))\(StudyTime.endHint(c))"
            if originalTime && total != c.minutes {
                text += " · 기존 총 예상 \(WorkloadPlan.duration(total)) 유지"
            }
            return text
        }
        if let m = Int(manualText.trimmingCharacters(in: .whitespaces)), m > 0 {
            return "예상 \(WorkloadPlan.duration(m))"
        }
        return "시각 미정 · 예상 시간 입력"
    }

    var progressHint: String {
        guard let p = progress else { return "0~100%를 입력하세요." }
        return p == 100 ? "공부 계획 완료" : "\(p)% 진행 중"
    }
}

struct DetailsDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @Environment(\.dismiss) private var dismiss
    let request: EditRequest
    let focusPlans: Bool

    @State private var task: TaskItem
    @State private var isLife: Bool
    @State private var notes: String
    @State private var title: String
    @State private var subject: String
    @State private var entry: SchedSubjectEntry
    @State private var priority: String
    @State private var date: Date
    @State private var start: Int?
    @State private var end: Int?
    @State private var prep: Date?
    @State private var estimateText: String
    @State private var goalOn: Bool
    @State private var goalDate: Date
    @State private var goalTime: Int?
    @State private var parentFixed: Bool
    @State private var steps: [SchedStepDraft]
    @State private var status = ""
    @State private var alert: SchedAlert?
    @State private var confirmedDeadline: Set<String> = []
    @State private var saving = false
    @State private var prepared = false
    @State private var scrollTarget: String?
    @FocusState private var focusedStep: String?

    init(request: EditRequest, focusPlans: Bool) {
        self.request = request
        self.focusPlans = focusPlans
        let t = request.task
        let studyOnly = t.effectiveKind == TaskKinds.study
        _task = State(initialValue: t)
        _isLife = State(initialValue: t.isLife)
        _title = State(initialValue: t.title)
        _notes = State(initialValue: t.notes)
        _subject = State(initialValue: t.subject)
        var e = SchedSubjectEntry()
        e.manual = !t.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        _entry = State(initialValue: e)
        _priority = State(initialValue: TaskPriority.display(t.priority))
        _date = State(initialValue: studyOnly ? WorkloadPlan.defaultDay(t) : t.deadline.startOfDay)
        _start = State(initialValue: t.startTime.map { Int($0.timeOfDaySeconds) / 60 } ?? 0)
        _end = State(initialValue: Int(t.deadline.timeOfDaySeconds) / 60)
        _prep = State(initialValue: t.preparationDate)
        _estimateText = State(initialValue: String(t.estimatedMinutes))
        _goalOn = State(initialValue: t.goalDeadline != nil)
        _goalDate = State(initialValue: (t.goalDeadline ?? t.deadline).startOfDay)
        _goalTime = State(initialValue: t.goalDeadline.map { Int($0.timeOfDaySeconds) / 60 } ?? 18 * 60)
        _parentFixed = State(initialValue: t.scheduleFixed)
        _steps = State(initialValue: t.steps.map { SchedStepDraft(existing: $0) })
    }

    private var kind: String { task.effectiveKind }
    private var studyOnly: Bool { kind == TaskKinds.study }
    private var deadlineOnly: Bool { TaskKinds.deadlineOnly(kind) }

    private var dialogTitle: String {
        if request.isNew { return "할 일 상세 설정" }
        if focusPlans { return TaskKinds.display(kind) + " 세부 계획" }
        return "할 일 수정"
    }

    private var height: CGFloat {
        let h = NSScreen.main?.visibleFrame.height ?? 900
        return min(810, h - 30)
    }

    private var subjectBinding: Binding<String> {
        Binding<String>(get: {
            subject
        }, set: { value in
            if value != subject {
                subject = value
                entry.manual = true
                entry.pendingCandidate = nil
            }
        })
    }

    // Study: 배정 시간 · 자동 계산.
    private var parentClock: StudyTimeEdit? {
        guard let s = start, let e = end, let m = StudyTime.duration(s * 60, e * 60) else { return nil }
        return StudyTimeEdit(start: s * 60, end: e * 60, minutes: m)
    }

    private var parentOriginalTime: Bool {
        guard !request.isNew, let c = parentClock else { return false }
        let s = task.startTime.map { Int($0.timeOfDaySeconds) } ?? 0
        return c.start == s && c.end == Int(task.deadline.timeOfDaySeconds)
    }

    private var studyEstimateText: String {
        guard let c = parentClock else { return "" }
        return String(parentOriginalTime ? StudyTime.effectiveEstimate(task) : c.minutes)
    }

    private var studyHint: String {
        guard let c = parentClock else { return "시작·종료 시각 확인" }
        var text = "\(WorkloadPlan.duration(c.minutes))\(StudyTime.endHint(c))"
        let effective = StudyTime.effectiveEstimate(task)
        if parentOriginalTime && effective != c.minutes {
            text += " · 기존 총 예상 \(WorkloadPlan.duration(effective)) 유지"
        }
        return text
    }

    private var totalText: String {
        if steps.isEmpty { return "세부 계획 없음 · 아래에서 계획을 추가하세요." }
        var total = 0
        var remaining = 0
        var missing = 0
        for s in steps {
            if let m = Int(s.minutesText.trimmingCharacters(in: .whitespaces)), m > 0, m <= 100000 {
                total += m
                remaining += TaskItem.remaining(m, s.effectiveProgress)
            } else {
                missing += 1
            }
        }
        return "총 \(WorkloadPlan.duration(total)) · 남은 \(WorkloadPlan.duration(remaining))" + (missing > 0 ? " · 시간 미입력 \(missing)개" : "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(dialogTitle).ff(17, bold: true)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                }
                .focusButton(compact: true)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        formTop
                        formMiddle
                        if !studyOnly {
                            plansSection
                        }
                        Text("메모").ff(14, bold: true)
                        TextEditor(text: $notes).frame(height: 84).overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.muted.opacity(0.35)))
                        footer
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    if focusPlans && !studyOnly {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            withAnimation {
                                proxy.scrollTo("plansHeader", anchor: .top)
                            }
                        }
                    }
                }
                .onChange(of: scrollTarget) { _, target in
                    if let target {
                        withAnimation {
                            proxy.scrollTo(target, anchor: .center)
                        }
                        scrollTarget = nil
                    }
                }
            }
        }
        .frame(width: 570, height: height)
        .background(Theme.canvas)
        .foregroundStyle(Theme.ink)
        .schedAlert($alert)
        .onAppear {
            prepare()
        }
        .task(id: title) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if Task.isCancelled { return }
            subject = entry.fillKnown(title: title, subject: subject, aliases: model.prefs.subjectAliases)
        }
    }

    private var formTop: some View {
        VStack(alignment: .leading, spacing: 0) {
            if studyOnly {
                SchedCheckToggle(label: "생활 일정 (공부시간 제외)", isOn: $isLife)
            }
            FormField("할 일 이름") {
                FocusTextField(placeholder: "", text: $title)
            }
            FormField("과목 / 분류") {
                FocusTextField(placeholder: "", text: subjectBinding)
                    .help(entry.tooltip)
            }
            FormField("중요도") {
                ScheduleChoiceMenu(options: TaskPriority.all, selection: $priority, field: true, tint: { Theme.priority($0) })
            }
            FormField(deadlineOnly ? "공식 " + TaskKinds.deadlineLabel(kind) + " 날짜" : "일정 날짜") {
                DateInput(date: requiredDate($date))
            }
            if !deadlineOnly {
                FormField("시작 시간 (시:분)") {
                    TimeInput(minutes: $start)
                }
            }
            FormField(deadlineOnly ? "공식 마감 시각 (시:분)" : "종료 시각 (시:분)") {
                TimeInput(minutes: $end)
            }
        }
    }

    private var formMiddle: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormField("준비 시작일 (선택)") {
                DateInput(date: $prep, optional: true)
            }
            SchedWideButton("준비 시작일 지우기") {
                prep = nil
            }
            if !studyOnly {
                FormField("총 예상 시간 (분, 세부 계획이 없을 때)") {
                    FocusTextField(placeholder: "", text: $estimateText)
                        .disabled(!steps.isEmpty)
                        .opacity(steps.isEmpty ? 1 : 0.5)
                }
                .padding(.top, 9)
                SchedWideButton("내 기록으로 예상시간 추천") {
                    schedSuggestDuration(model, subject: subject, kind: kind, title: title, blocked: !steps.isEmpty, alert: $alert) { m in
                        estimateText = String(m)
                    }
                }
            } else {
                FormField("배정 시간 · 자동 계산") {
                    Text(studyHint)
                        .ff(18, bold: true)
                        .foregroundStyle(Theme.ink(TaskKinds.study))
                }
                .padding(.top, 9)
                SchedWideButton("내 기록으로 시간 추천") {
                    suggestStudySlot()
                }
            }
            goalAndFixed
        }
    }

    @ViewBuilder
    private var goalAndFixed: some View {
        if deadlineOnly {
            SchedCheckToggle(label: "내 목표 마감 사용", isOn: $goalOn)
                .padding(.top, 8)
            if goalOn {
                FormField("내 목표 날짜") {
                    DateInput(date: requiredDate($goalDate))
                }
                FormField("내 목표 시각 (시:분)") {
                    TimeInput(minutes: $goalTime)
                }
            }
        }
        if studyOnly {
            SchedCheckToggle(label: "시간 고정 (자동 배치 제외)", isOn: $parentFixed)
                .padding(.top, 8)
        }
    }

    private var plansSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(kind == TaskKinds.exam ? "시험 공부 세부 계획" : kind + " 세부 계획")
                .ff(20, bold: true)
                .foregroundStyle(Theme.ink(kind))
                .padding(.top, 15)
                .id("plansHeader")
            Text(totalText)
                .ff(14, bold: true)
                .foregroundStyle(Theme.ink)
                .padding(.top, 6)
                .padding(.bottom, 8)
            ForEach(steps) { s in
                SchedStepDraftCard(step: stepBinding(s.id), kind: kind, subject: subject, focused: $focusedStep, alert: $alert) {
                    confirmDelete(s.id)
                }
                .id(s.id)
            }
            SchedWideButton("+ 세부 계획 추가", role: .primary) {
                addStep()
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !status.isEmpty {
                Text(status)
                    .ff(12)
                    .foregroundStyle(Theme.errorInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            SchedWideButton(request.isNew ? "할 일 등록" : "변경 저장", role: .primary) {
                save()
            }
            .disabled(saving)
        }
    }

    private func stepBinding(_ id: String) -> Binding<SchedStepDraft> {
        Binding<SchedStepDraft>(get: {
            steps.first(where: { $0.id == id }) ?? SchedStepDraft.placeholder(id)
        }, set: { value in
            if let i = steps.firstIndex(where: { $0.id == id }) {
                steps[i] = value
            }
        })
    }

    private func prepare() {
        if prepared { return }
        prepared = true
        entry.names = model.subjects
        subject = entry.fillKnown(title: title, subject: subject, aliases: model.prefs.subjectAliases)
    }

    private func close() {
        dismiss()
        dialogs.close()
    }

    private func confirmDelete(_ id: String) {
        let name = steps.first(where: { $0.id == id })?.title ?? ""
        alert = SchedAlert(title: "단계 삭제", message: "'\(name)' 단계를 삭제할까요?", question: true, onYes: {
            steps.removeAll { $0.id == id }
        })
    }

    private func addStep() {
        let latest = date.startOfDay
        let today = Date().startOfDay
        var s = TaskStep(title: "", estimatedMinutes: 60)
        s.plannedDate = today < latest ? today : latest
        let draft = SchedStepDraft(new: s)
        steps.append(draft)
        status = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            focusedStep = draft.id
            scrollTarget = draft.id
        }
    }

    /// SuggestStudySlot: personal estimate applied as a new end time.
    private func suggestStudySlot() {
        guard let c = parentClock, let a = start else {
            alert = SchedAlert.info("시작·종료 시각을 입력하세요.")
            return
        }
        schedSuggestDuration(model, subject: subject, kind: TaskKinds.study, title: title, blocked: false, alert: $alert) { minutes in
            if minutes == c.minutes { return }
            if minutes <= 0 || minutes >= 1440 {
                alert = SchedAlert.info("추천 시간이 하루 범위를 넘습니다.")
                return
            }
            end = (a + minutes) % 1440
        }
    }

    // MARK: Save (validation order of ExtraWindows.Details)

    private func save() {
        status = ""
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let et = end else {
            status = "이름, 날짜, 종료/마감 시각(HH:mm)을 확인하세요."
            return
        }
        let exam = kind == TaskKinds.exam
        var minutes = task.estimatedMinutes
        if steps.isEmpty {
            let text = studyOnly ? studyEstimateText : estimateText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let m = Int(text), m >= 0, m <= 100000 else {
                status = "예상 소요 시간은 0~100000분으로 입력하세요."
                return
            }
            minutes = m
        }
        let base = date.startOfDay
        var due = base.adding(seconds: et * 60)
        var begin: Date?
        if !deadlineOnly {
            guard let st = start else {
                status = "시작 시각을 HH:mm 형식으로 확인하세요."
                return
            }
            let b = base.adding(seconds: st * 60)
            begin = b
            if studyOnly && StudyTime.duration(st * 60, et * 60) != nil {
                due = StudyTime.endAt(base, st * 60, et * 60)
            } else if b >= due {
                status = "시작과 종료 시각은 달라야 합니다. 시험은 같은 날 종료 시각을 지정하세요."
                return
            }
        }
        if request.isNew && due <= Date() {
            status = "마감 또는 종료 시각은 현재 이후로 설정하세요."
            return
        }
        var goal: Date?
        if deadlineOnly && goalOn {
            guard let gt = goalTime else {
                status = "목표 마감 날짜와 시각(HH:mm)을 확인하세요."
                return
            }
            let g = goalDate.startOfDay.adding(seconds: gt * 60)
            if g >= due {
                status = "개인 목표는 공식 마감보다 앞이어야 합니다."
                return
            }
            goal = g
        }
        if let p = prep, p.startOfDay > (goal ?? begin ?? due).startOfDay {
            status = "준비 시작일은 목표 또는 일정 날짜보다 늦을 수 없습니다."
            return
        }
        let examStart: Date? = exam ? begin : nil
        let latestStepDay = (examStart ?? due).startOfDay
        let officialChanged = due != task.deadline || (exam && begin != task.startTime)
        if !studyOnly && steps.isEmpty, let existing = task.plannedDate, existing.startOfDay > latestStepDay, officialChanged {
            status = "현재 공부 예정일이 변경하려는 시험/마감보다 늦어요. 먼저 진행률에서 예정일을 수정하세요."
            return
        }
        guard let built = buildSteps(latestStepDay: latestStepDay, officialChanged: officialChanged) else { return }
        let limit = goal ?? (examStart ?? due)
        if askDeadline(built, limit: limit) { return }
        if !isLife && askSubject() { return }
        var draft = task
        draft.isLife = studyOnly && isLife
        draft.title = name
        draft.updateNotes(notes)
        draft.subject = draft.isLife ? "" : subject.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.priority = priority
        draft.estimatedMinutes = minutes
        draft.deadline = due
        draft.startTime = begin
        draft.goalDeadline = goal
        draft.preparationDate = prep?.startOfDay
        draft.steps = built
        draft.scheduleFixed = studyOnly && parentFixed
        if studyOnly { draft.plannedDate = base }
        commit(draft)
    }

    /// Step validation; nil when a message was shown.
    private func buildSteps(latestStepDay: Date, officialChanged: Bool) -> [TaskStep]? {
        var built: [TaskStep] = []
        for s in steps {
            let trimmed = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let planned = s.date,
                  let stepTime = Int(s.minutesText.trimmingCharacters(in: .whitespaces)), stepTime >= 1, stepTime <= 100000,
                  let percent = s.progress else {
                status = "모든 세부 계획의 이름, 예정 날짜, 시간, 진행률(0~100%)을 확인하세요."
                return nil
            }
            let plannedDay = planned.startOfDay
            if plannedDay > latestStepDay {
                let keeps = !officialChanged && task.steps.contains { old in
                    old.id == s.id && old.plannedDate?.startOfDay == plannedDay
                }
                if !keeps {
                    status = "'\(s.title)'의 날짜는 시험 시작 또는 공식 마감 날짜 이후일 수 없습니다."
                    return nil
                }
            }
            var clock = StudyTimeEdit(start: nil, end: nil, minutes: stepTime)
            if s.start != nil || s.end != nil {
                guard let c = s.clock else {
                    status = "'\(s.title)'의 시작·종료 시각을 다르게 입력하거나 둘 다 비워주세요."
                    return nil
                }
                clock = c
            }
            let unchanged = s.original != nil && clock.start != nil && clock.start == s.original?.plannedStart && clock.end == s.original?.plannedEnd
            var step = s.step
            step.progressPercent = percent
            step.done = percent == 100
            step.title = trimmed
            step.estimatedMinutes = unchanged ? (s.original?.effectiveEstimatedMinutes ?? clock.minutes) : clock.minutes
            step.plannedStart = clock.start
            step.plannedEnd = clock.end
            step.plannedDate = plannedDay
            step.scheduleFixed = s.fixed
            built.append(step)
        }
        return built
    }

    /// 기한 확인 for changed timed steps ending after the official date or goal. True = waiting.
    private func askDeadline(_ built: [TaskStep], limit: Date) -> Bool {
        for step in built {
            guard let d = step.plannedDate, let a = step.plannedStart, let b = step.plannedEnd, step.effectiveProgress < 100 else { continue }
            let old = task.step(step.id)
            let changed = old == nil || old?.plannedDate?.startOfDay != d.startOfDay || old?.plannedStart != a || old?.plannedEnd != b
            if changed && StudyTime.endAt(d, a, b) > limit && !confirmedDeadline.contains(step.id) {
                let id = step.id
                alert = SchedAlert(title: "기한 확인",
                                   message: "'\(step.title)'의 종료가 시험/제출 기한 또는 개인 목표를 넘어요. 그래도 저장할까요?",
                                   question: true,
                                   onYes: {
                                       confirmedDeadline.insert(id)
                                       save()
                                   })
                return true
            }
        }
        return false
    }

    /// Subject resolution (과목 확인 / 새 과목 확인). True = waiting or stopped.
    private func askSubject() -> Bool {
        let r = entry.resolve(title: title, subject: subject, aliases: model.prefs.subjectAliases)
        subject = r.1
        switch r.0 {
        case .proceed:
            return false
        case .ambiguous:
            alert = SchedAlert(title: "과목 확인",
                               message: "과목명이 여러 개일 수 있습니다. 직접 과목을 지정할까요?\n아니요: 미분류로 저장",
                               question: true,
                               onYes: { status = "과목을 확인하세요." },
                               onNo: {
                                   entry.manual = true
                                   save()
                               })
            return true
        case .newCandidate(let c):
            alert = SchedAlert(title: "새 과목 확인",
                               message: "'\(c)' 과목으로 등록할까요?\n아니요: 미분류로 저장",
                               question: true,
                               cancel: true,
                               onYes: {
                                   subject = c
                                   entry.pendingCandidate = nil
                                   entry.manual = true
                                   save()
                               },
                               onNo: {
                                   subject = ""
                                   entry.pendingCandidate = nil
                                   entry.manual = true
                                   save()
                               },
                               onCancel: { status = "과목을 확인하세요." })
            return true
        }
    }

    private func commit(_ draft: TaskItem) {
        if saving { return }
        saving = true
        let isNew = request.isNew
        model.run({ options in
            model.saveTaskDetails(draft, isNew: isNew, options: options)
        }, onFinish: { result in
            saving = false
            if result.succeeded {
                afterSave(draft.id)
            } else {
                status = result.message
            }
        })
    }

    private func afterSave(_ id: String) {
        let isNew = request.isNew
        guard let saved = model.task(id), saved.countsAsStudy,
              let c = entry.aliasCandidate(title: title, subject: saved.subject, knownNames: model.subjects, aliases: model.prefs.subjectAliases) else {
            finish(id, isNew: isNew)
            return
        }
        let subjectName = saved.subject
        alert = SchedAlert(title: "과목 별칭 기억",
                           message: "앞으로 '\(c)'도 '\(subjectName)' 과목으로 자동 분류할까요?",
                           question: true,
                           onYes: {
                               let r = model.setAlias(alias: c, subject: subjectName, options: ActionOptions(confirmed: [.overwriteAlias]))
                               if !r.succeeded && !r.message.isEmpty { model.notify(r.message) }
                               finish(id, isNew: isNew)
                           },
                           onNo: { finish(id, isNew: isNew) })
    }

    private func finish(_ id: String, isNew: Bool) {
        close()
        if isNew {
            model.scheduleDidAdd(id)
        }
    }
}

/// Step card (Card panel with a 3 px left border in kind ink).
struct SchedStepDraftCard: View {
    @EnvironmentObject var model: AppModel
    @Binding var step: SchedStepDraft
    var kind: String
    var subject: String
    var focused: FocusState<String?>.Binding
    @Binding var alert: SchedAlert?
    var onDelete: () -> Void

    private var minutesBinding: Binding<String> {
        Binding<String>(get: {
            step.minutesText
        }, set: { value in
            if !step.fixedTime { step.manualText = value }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            FormField("공부 내용 / 목표") {
                HStack(spacing: 5) {
                    FocusTextField(placeholder: "", text: $step.title)
                        .focused(focused, equals: step.id)
                    Button("삭제") {
                        onDelete()
                    }
                    .focusButton(size: 14, compact: true)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                FormField("예정 날짜") {
                    DateInput(date: $step.date)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    FormField("예상 시간 (분)") {
                        FocusTextField(placeholder: "", text: minutesBinding)
                            .disabled(step.fixedTime)
                            .opacity(step.fixedTime ? 0.6 : 1)
                    }
                    Button("시간 추천") {
                        suggest()
                    }
                    .focusButton(size: 14, compact: true)
                }
                .frame(width: 130)
            }
            HStack(alignment: .top, spacing: 12) {
                FormField("공부 시작 (시:분, 선택)") {
                    TimeInput(minutes: $step.start, optional: true)
                }
                FormField("공부 종료 (시:분, 선택)") {
                    TimeInput(minutes: $step.end, optional: true)
                }
                Spacer(minLength: 0)
            }
            Text(step.timeHint)
                .ff(15, bold: true)
                .foregroundStyle(Theme.ink(kind))
            SchedCheckToggle(label: "시간 고정 (자동 배치 제외)", isOn: $step.fixed)
            FormField("진행률 (%)") {
                FocusTextField(placeholder: "", text: $step.progressText)
            }
            Text(step.progressHint)
                .ff(12)
                .foregroundStyle(Theme.muted)
        }
        .padding(10)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill)
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.ink(kind)).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .padding(.top, 6)
    }

    private func suggest() {
        let binding = $step
        schedSuggestDuration(model, subject: subject, kind: kind, title: step.title, blocked: step.fixedTime, alert: $alert) { m in
            binding.wrappedValue.manualText = String(m)
        }
    }
}

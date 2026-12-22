import SwiftUI
import AppKit
import FocusCore

// Schedule dialogs (inv-widget §3.9 일정 추가, §3.6 진행률, §3.17 일괄 편집, §3.5 중요 일정)
// and the SubjectEntry / personal-estimate helpers they share with DetailsDialog.

// MARK: - SubjectEntry (automatic subject recognition + prompts)

struct SchedSubjectEntry {
    enum Resolution {
        case proceed
        case ambiguous
        case newCandidate(String)
    }

    var names: [String] = []
    var manual = false
    var pendingCandidate: String?
    var tooltip = "과목을 입력하거나 비워두세요. 새로운 과목명 후보는 저장할 때 확인합니다."

    func inspect(_ title: String, _ aliases: [String: String]) -> SubjectRecognition.Match {
        SubjectRecognition.recognize(title, subjects: names, aliases: aliases)
    }

    /// FillKnown: returns the subject text to show.
    mutating func fillKnown(title: String, subject: String, aliases: [String: String]) -> String {
        if manual { return subject }
        let match = inspect(title, aliases)
        pendingCandidate = (match.subject == nil && !match.ambiguous) ? match.proposed : nil
        let suggested = match.subject ?? pendingCandidate
        if match.subject != nil {
            tooltip = "제목에서 자동 인식한 과목입니다. 직접 수정할 수 있어요."
        } else if let p = match.proposed, !match.ambiguous {
            tooltip = "새 과목 후보: \(p) · 저장할 때 확인합니다."
        } else {
            tooltip = "과목을 입력하거나 비워두세요. 새로운 과목명 후보는 저장할 때 확인합니다."
        }
        return suggested ?? ""
    }

    /// Resolve: whether a 과목 확인 / 새 과목 확인 prompt is needed.
    mutating func resolve(title: String, subject: String, aliases: [String: String]) -> (Resolution, String) {
        let current = fillKnown(title: title, subject: subject, aliases: aliases)
        if manual || (pendingCandidate == nil && !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            return (.proceed, current)
        }
        let match = inspect(title, aliases)
        if match.ambiguous { return (.ambiguous, current) }
        if let c = pendingCandidate { return (.newCandidate(c), current) }
        return (.proceed, current)
    }

    /// RememberAlias conditions: the candidate to offer, or nil.
    func aliasCandidate(title: String, subject: String, knownNames: [String], aliases: [String: String]) -> String? {
        guard manual, let candidate = SubjectRecognition.candidate(title) else { return nil }
        let s = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || candidate.caseInsensitiveCompare(subject) == .orderedSame { return nil }
        if knownNames.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) { return nil }
        if aliases[candidate] == subject { return nil }
        return candidate
    }
}

/// SuggestDuration: personal estimate from completed records (개인 예상시간).
@MainActor
func schedSuggestDuration(_ model: AppModel, subject: String, kind: String, title: String, blocked: Bool,
                          alert: Binding<SchedAlert?>, apply: @escaping (Int) -> Void) {
    if blocked {
        alert.wrappedValue = SchedAlert.info("배정된 시작·종료 시각을 조정해 주세요.")
        return
    }
    if !model.prefs.personalizationEnabled {
        alert.wrappedValue = SchedAlert.info("설정에서 개인화 추천을 켜세요.")
        return
    }
    guard let learned = Personalization.find(model.personalizationEstimates(), subject: subject, kind: kind, title: title) else {
        alert.wrappedValue = SchedAlert.info("같은 과목과 공부 유형에서 실제시간을 입력한 완료 기록 3건이 필요해요.")
        return
    }
    let minutes = learned.minutes
    alert.wrappedValue = SchedAlert(title: "개인 예상시간",
                                    message: "\(learned.subject) · \(learned.type) · 실제 기록 \(learned.count)건\n추천 \(minutes)분을 적용할까요?",
                                    question: true,
                                    onYes: { apply(minutes) })
}

/// Full-width dialog button (ExtraWindows.Button: stretched, margin top 8).
struct SchedWideButton: View {
    var title: String
    var role: FocusButtonRole = .normal
    var action: () -> Void

    init(_ title: String, role: FocusButtonRole = .normal, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .focusButton(role)
        .padding(.top, 8)
    }
}

// MARK: - 일정 추가 (§3.9)

struct AddScheduleDialog: View {
    enum Field: Hashable {
        case title
        case subject
    }

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @Environment(\.dismiss) private var dismiss
    let kindParam: String?
    let dayParam: Date?

    @State private var prepared = false
    @State private var initialKind = TaskKinds.study
    @State private var kind = TaskKinds.study
    @State private var kindManual = false
    @State private var title = ""
    @State private var subject = ""
    @State private var entry = SchedSubjectEntry()
    @State private var day = Date().startOfDay
    @State private var start: Int? = 540
    @State private var end: Int? = 600
    @State private var estimateText = ""
    @State private var priority = "보통"
    @State private var moreOpen = false
    @State private var status = ""
    @State private var alert: SchedAlert?
    @State private var memoryEntries: [Personalization.Entry] = []
    @State private var memoryEstimates: [Personalization.Estimate] = []
    @State private var saving = false
    @FocusState private var focus: Field?

    init(kind: String?, day: Date?) {
        self.kindParam = kind
        self.dayParam = day
    }

    private var deadlineOnly: Bool { TaskKinds.deadlineOnly(kind) }
    private var studyLike: Bool { kind == TaskKinds.study || kind == TaskKinds.life }
    private var storedKind: String { kind == TaskKinds.life ? TaskKinds.study : kind }

    private var kindNames: [String] { TaskKinds.displayOrder.map { TaskKinds.display($0) } }

    private var kindBinding: Binding<String> {
        Binding<String>(get: {
            TaskKinds.display(kind)
        }, set: { name in
            if let k = TaskKinds.displayOrder.first(where: { TaskKinds.display($0) == name }) {
                kind = k
                kindManual = true
            }
        })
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

    private var durationText: String {
        guard let a = start, let e = end, let m = StudyTime.duration(a * 60, e * 60) else { return "시작·종료 시간 확인" }
        let edit = StudyTimeEdit(start: a * 60, end: e * 60, minutes: m)
        return "예상 \(WorkloadPlan.duration(m))\(StudyTime.endHint(edit))"
    }

    var body: some View {
        DialogFrame("일정 추가", width: 480) {
            FormField("종류") {
                ScheduleChoiceMenu(options: kindNames, selection: kindBinding, field: true)
            }
            FormField("일정 이름") {
                FocusTextField(placeholder: "", text: $title)
                    .focused($focus, equals: .title)
            }
            entryMemory
            FormField("과목 / 분류") {
                FocusTextField(placeholder: "", text: subjectBinding)
                    .focused($focus, equals: .subject)
                    .help(entry.tooltip)
            }
            FormField("날짜") {
                DateInput(date: requiredDate($day))
            }
            timesRow
            if studyLike {
                Text(durationText)
                    .ff(14, bold: true)
                    .foregroundStyle(Theme.ink(TaskKinds.study))
                    .padding(.top, 3)
                    .padding(.bottom, 4)
            } else {
                FormField("예상 공부시간 (분, 선택)") {
                    FocusTextField(placeholder: "", text: $estimateText)
                }
            }
            DisclosureGroup(isExpanded: $moreOpen) {
                FormField("중요도") {
                    ScheduleChoiceMenu(options: TaskPriority.all, selection: $priority, field: true, tint: { Theme.priority($0) })
                }
                .padding(.top, 4)
            } label: {
                Text("추가 옵션").ff(14).foregroundStyle(Theme.ink)
            }
            addButtons
        }
        .schedAlert($alert)
        .onAppear {
            prepare()
        }
        .onChange(of: title) { _, value in
            classify(value)
        }
        .task(id: title) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if Task.isCancelled { return }
            subject = entry.fillKnown(title: title, subject: subject, aliases: model.prefs.subjectAliases)
        }
    }

    private var addButtons: some View {
        VStack(alignment: .leading, spacing: 0) {
            StatusText(text: status)
            Button {
                save(advanced: false)
            } label: {
                Text("등록").frame(maxWidth: .infinity)
            }
            .focusButton(.primary)
            .keyboardShortcut(.defaultAction)
            .disabled(saving)
            .padding(.top, 8)
            FocusLink("상세 설정 · 세부계획") {
                save(advanced: true)
            }
            .padding(.top, 6)
            SchedWideButton("취소") {
                close()
            }
        }
    }

    private var timesRow: some View {
        HStack(alignment: .top, spacing: 9) {
            if !deadlineOnly {
                FormField("시작 (시:분)") {
                    TimeInput(minutes: $start)
                }
            }
            FormField(deadlineOnly ? TaskKinds.deadlineLabel(kind) + " (시:분)" : "종료 (시:분)") {
                TimeInput(minutes: $end)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var entryMemory: some View {
        let q = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.prefs.personalizationEnabled && !q.isEmpty {
            let type = storedKind
            let matches = Array(memoryEntries.filter { e in
                e.kind == type && e.title.localizedCaseInsensitiveContains(q) && e.title.caseInsensitiveCompare(q) != .orderedSame
            }.prefix(4))
            let recommendation = Personalization.find(memoryEstimates, subject: subject, kind: type, title: q)
            if !matches.isEmpty || recommendation != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if !matches.isEmpty {
                        SchedFlowLayout(spacing: 4, lineSpacing: 4) {
                            ForEach(matches, id: \.key) { e in
                                Button(e.title + (e.minutes > 0 ? " · \(e.minutes)분" : "")) {
                                    applyEntry(e)
                                }
                                .focusButton(size: 13, compact: true)
                            }
                        }
                    }
                    if let r = recommendation {
                        FocusLink("추천 \(r.minutes)분 · 실제 기록 \(r.count)건") {
                            applyMinutes(r.minutes)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }

    private func prepare() {
        if prepared { return }
        prepared = true
        let defaults = model.scheduleAddDefaults()
        let k = kindParam ?? defaults.kind
        initialKind = TaskKinds.displayOrder.contains(k) ? k : TaskKinds.study
        kind = initialKind
        day = (dayParam ?? defaults.day).startOfDay
        let current = Date()
        let next = current.addingMinutes(15)
        if day == current.startOfDay && next.startOfDay == day {
            let m = next.secondsOfDay / 60
            start = m
            end = (m + 60) % 1440
        } else {
            start = 540
            end = 600
        }
        entry.names = model.subjects
        if model.prefs.personalizationEnabled {
            memoryEntries = model.personalizationEntries()
            memoryEstimates = model.personalizationEstimates()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            focus = .title
        }
    }

    /// LifeClassification: while the kind is untouched, typing switches 공부 ↔ 생활.
    private func classify(_ value: String) {
        if kindManual { return }
        if initialKind != TaskKinds.study && initialKind != TaskKinds.life { return }
        if let life = model.lifeSuggestion(value) {
            kind = life ? TaskKinds.life : TaskKinds.study
        }
    }

    private func applyMinutes(_ m: Int) {
        if storedKind == TaskKinds.study {
            if let a = start, m > 0, m < 1440 {
                end = (a + m) % 1440
            }
        } else {
            estimateText = String(m)
        }
    }

    private func applyEntry(_ e: Personalization.Entry) {
        let type = storedKind
        title = e.title
        subject = e.subject
        entry.manual = true
        entry.pendingCandidate = nil
        let learned = Personalization.find(memoryEstimates, subject: e.subject, kind: type, title: e.title)
        let minutes = learned?.minutes ?? e.minutes
        if minutes > 0 {
            applyMinutes(minutes)
        }
    }

    private func close() {
        dismiss()
        dialogs.close()
    }

    private func save(advanced: Bool) {
        status = ""
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            status = "일정 이름을 입력하세요."
            focus = .title
            return
        }
        guard let e = end else {
            status = "날짜와 종료 또는 제출 시각을 확인하세요."
            return
        }
        let type = kind
        let assignment = TaskKinds.deadlineOnly(type)
        let base = day.startOfDay
        var due = base.adding(seconds: e * 60)
        var begin: Date?
        var minutes = 0
        if !assignment {
            guard let a = start else {
                status = "시작 시각을 확인하세요."
                return
            }
            let b = base.adding(seconds: a * 60)
            begin = b
            if studyLike, let m = StudyTime.duration(a * 60, e * 60) {
                minutes = m
                due = StudyTime.endAt(base, a * 60, e * 60)
            } else if due <= b {
                status = "시작·종료 시각을 확인하세요. 시험은 같은 날 종료해야 합니다."
                return
            }
        }
        let est = estimateText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !studyLike && !est.isEmpty {
            guard let m = Int(est), m >= 0, m <= 100000 else {
                status = "예상시간은 0~100000분으로 입력하세요."
                return
            }
            minutes = m
        }
        if due <= Date() {
            status = "종료 또는 제출 시각을 현재 이후로 설정하세요."
            return
        }
        if type != TaskKinds.life {
            let aliases = model.prefs.subjectAliases
            subject = entry.fillKnown(title: title, subject: subject, aliases: aliases)
            if !advanced {
                let r = entry.resolve(title: title, subject: subject, aliases: aliases)
                subject = r.1
                if askSubject(r.0) { return }
            }
        }
        let draft = makeDraft(name: name, begin: begin, due: due, minutes: minutes)
        if advanced {
            dialogs.open(.details(request: EditRequest(task: draft, isNew: true), focusPlans: false))
            return
        }
        if saving { return }
        saving = true
        model.run({ options in
            model.addTask(draft, options: options)
        }, onFinish: { result in
            saving = false
            if result.succeeded {
                afterSave(draft.id)
            } else {
                status = result.message
            }
        })
    }

    /// Shows 과목 확인 / 새 과목 확인 when needed. Returns true if saving must wait.
    private func askSubject(_ resolution: SchedSubjectEntry.Resolution) -> Bool {
        switch resolution {
        case .proceed:
            return false
        case .ambiguous:
            alert = SchedAlert(title: "과목 확인",
                               message: "과목명이 여러 개일 수 있습니다. 직접 과목을 지정할까요?\n아니요: 미분류로 저장",
                               question: true,
                               onYes: { focus = .subject },
                               onNo: {
                                   entry.manual = true
                                   save(advanced: false)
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
                                   save(advanced: false)
                               },
                               onNo: {
                                   subject = ""
                                   entry.pendingCandidate = nil
                                   entry.manual = true
                                   save(advanced: false)
                               })
            return true
        }
    }

    private func makeDraft(name: String, begin: Date?, due: Date, minutes: Int) -> TaskItem {
        let stored = storedKind
        var t = TaskItem.make(kind: stored, title: name)
        t.category = stored
        t.isLife = kind == TaskKinds.life
        t.priority = priority
        t.subject = kind == TaskKinds.life ? "" : subject.trimmingCharacters(in: .whitespacesAndNewlines)
        t.startTime = begin
        t.deadline = due
        t.hasDeadline = TaskKinds.deadlineOnly(kind)
        t.estimatedMinutes = minutes
        t.plannedDate = studyLike ? day.startOfDay : nil
        return t
    }

    private func afterSave(_ id: String) {
        guard let saved = model.task(id) else {
            finish(id)
            return
        }
        let candidate = saved.countsAsStudy ? entry.aliasCandidate(title: title, subject: saved.subject, knownNames: model.subjects, aliases: model.prefs.subjectAliases) : nil
        if let c = candidate {
            let subjectName = saved.subject
            alert = SchedAlert(title: "과목 별칭 기억",
                               message: "앞으로 '\(c)'도 '\(subjectName)' 과목으로 자동 분류할까요?",
                               question: true,
                               onYes: {
                                   let r = model.setAlias(alias: c, subject: subjectName, options: ActionOptions(confirmed: [.overwriteAlias]))
                                   if !r.succeeded && !r.message.isEmpty { model.notify(r.message) }
                                   finish(id)
                               },
                               onNo: { finish(id) })
            return
        }
        finish(id)
    }

    private func finish(_ id: String) {
        close()
        model.scheduleDidAdd(id)
    }
}

// MARK: - 진행률 · 남은 공부 일정 (§3.6)

struct SchedProgressRow: Identifiable {
    var id: String
    var stepId: String?
    var title: String
    var postponed: Int
    var original: Date
    var estimate: Int
    var percentText: String
    var date: Date?
    var hasTime: Bool
    var start: Int?
    var end: Int?
    var originalStart: Int?
    var originalEnd: Int?
    var reason = ""
    /// Slot chosen in 일정 이동 · 시간 선택 (selectedSlots in Windows).
    var chosen: SchedChosenSlot?

    /// The chosen slot still matches the date and clock fields.
    var chosenMatches: Bool {
        guard let c = chosen, let d = date else { return false }
        return c.date == d.startOfDay && c.start == start && c.end == end
    }

    var percent: Int? {
        guard let p = Int(percentText.trimmingCharacters(in: .whitespaces)), p >= 0, p <= 100 else { return nil }
        return p
    }

    /// ReadTime: unchanged → nil edit; otherwise a validated StudyTimeEdit.
    func readTime() -> (ok: Bool, edit: StudyTimeEdit?) {
        if !hasTime || (start == originalStart && end == originalEnd) { return (true, nil) }
        if stepId != nil && start == nil && end == nil {
            return (true, StudyTimeEdit(start: nil, end: nil, minutes: estimate))
        }
        guard let s = start, let e = end, let m = StudyTime.duration(s * 60, e * 60) else { return (false, nil) }
        return (true, StudyTimeEdit(start: s * 60, end: e * 60, minutes: m))
    }
}

struct SchedChosenSlot {
    var date: Date
    var start: Int
    var end: Int
    var originalMinutes: Int
    var percent: Int
    var rest: Bool
}

/// Unsaved 진행률 rows kept while the move picker is open.
struct SchedProgressDraft {
    var taskId: String
    var rows: [SchedProgressRow]
}

struct ProgressDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @Environment(\.dismiss) private var dismiss
    let taskId: String
    let stepId: String?

    @State private var rows: [SchedProgressRow] = []
    @State private var prepared = false
    @State private var status = ""
    @State private var saving = false

    init(taskId: String, stepId: String?) {
        self.taskId = taskId
        self.stepId = stepId
    }

    var body: some View {
        DialogFrame("진행률 · 남은 공부 일정", width: 490) {
            if let task = model.task(taskId), !task.isCompleted {
                Text(task.title)
                    .ff(20, bold: true)
                    .foregroundStyle(Theme.ink)
                Text(summary)
                    .ff(16, bold: true)
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 8)
                    .padding(.bottom, 5)
                ForEach($rows) { $row in
                    SchedProgressRowCard(row: $row, taskId: taskId) { r in
                        openMovePicker(r)
                    }
                }
                if !status.isEmpty {
                    Text(status)
                        .ff(12)
                        .foregroundStyle(Theme.errorInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SchedWideButton("진행률 및 날짜 저장", role: .primary) {
                    save(task)
                }
                .disabled(saving)
            } else {
                Text("이미 완료되었거나 변경된 일정입니다.")
                    .ff(14)
                    .foregroundStyle(Theme.muted)
                SchedWideButton("닫기") {
                    close()
                }
            }
        }
        .onAppear {
            prepare()
        }
    }

    private var summary: String {
        var total = 0
        var remain = 0
        var weighted = 0.0
        var weight = 0.0
        for r in rows {
            guard let p = r.percent else { continue }
            let t = r.readTime()
            if !t.ok { continue }
            let minutes = t.edit?.minutes ?? r.estimate
            total += max(0, minutes)
            remain += TaskItem.remaining(minutes, p)
            let w = Double(max(1, minutes))
            weighted += w * Double(p)
            weight += w
        }
        let overall = weight > 0 ? Int((weighted / weight).rounded(.toNearestOrEven)) : 0
        return "전체 \(overall)%  ·  남은 예상 \(WorkloadPlan.duration(remain)) / \(WorkloadPlan.duration(total))"
    }

    private func prepare() {
        if prepared { return }
        prepared = true
        guard let task = model.task(taskId) else { return }
        if let draft = MovePickerResult.shared.takeDraft() as? SchedProgressDraft, draft.taskId == taskId, !draft.rows.isEmpty {
            rows = draft.rows
            applyChoice()
            return
        }
        var list: [SchedProgressRow] = []
        let steps = task.steps
        if steps.isEmpty {
            list.append(makeRow(task, nil))
        } else {
            for s in steps where stepId == nil || s.id == stepId {
                list.append(makeRow(task, s))
            }
        }
        rows = list
    }

    private func makeRow(_ task: TaskItem, _ step: TaskStep?) -> SchedProgressRow {
        let original = (step?.plannedDate ?? WorkloadPlan.defaultDay(task)).startOfDay
        let initial = step?.effectiveProgress ?? task.overallProgress
        let estimate = StudyTime.effectiveEstimate(task, step)
        let hasTime = step != nil || task.effectiveKind == TaskKinds.study
        var os: Int?
        var oe: Int?
        if let step {
            os = step.plannedStart.map { $0 / 60 }
            oe = step.plannedEnd.map { $0 / 60 }
        } else if hasTime {
            os = task.startTime.map { Int($0.timeOfDaySeconds) / 60 } ?? 0
            oe = Int(task.deadline.timeOfDaySeconds) / 60
        }
        return SchedProgressRow(id: step?.id ?? "parent", stepId: step?.id, title: step?.title ?? task.title,
                                postponed: PostponementLog.count(task, step?.id), original: original, estimate: estimate,
                                percentText: String(initial), date: original, hasTime: hasTime,
                                start: os, end: oe, originalStart: os, originalEnd: oe)
    }

    private func close() {
        dismiss()
        dialogs.close()
    }

    /// 시간표에서 이동: asks the picker for the minutes still needed, keeping the draft.
    private func openMovePicker(_ row: SchedProgressRow) {
        guard let p = row.percent, p < 100 else { return }
        let needed = TaskItem.remaining(row.estimate, p)
        MovePickerResult.shared.request(taskId: taskId, stepId: row.stepId, minutes: needed,
                                        returnTo: .progress(taskId: taskId, stepId: stepId),
                                        draft: SchedProgressDraft(taskId: taskId, rows: rows))
        dialogs.open(.movePicker(taskId: taskId, stepId: row.stepId))
    }

    /// Applies the picker's choice: date, start and end = start + needed minutes.
    private func applyChoice() {
        guard let c = MovePickerResult.shared.take(taskId: taskId),
              let i = rows.firstIndex(where: { $0.stepId == c.stepId }),
              let p = rows[i].percent else { return }
        let startMinute = c.start.secondsOfDay / 60
        let endMinute = c.end.secondsOfDay / 60
        rows[i].date = c.start.startOfDay
        rows[i].start = startMinute
        rows[i].end = endMinute
        rows[i].chosen = SchedChosenSlot(date: c.start.startOfDay, start: startMinute, end: endMinute,
                                         originalMinutes: rows[i].estimate, percent: p, rest: c.rest)
    }

    private func save(_ task: TaskItem) {
        status = ""
        var changes: [ProgressChange] = []
        let today = Date().startOfDay
        for r in rows {
            guard let p = r.percent, let picked = r.date else {
                status = "각 진행률을 0~100으로 입력하고 날짜를 선택해주세요."
                return
            }
            var date = picked.startOfDay
            if p == 100 { date = r.original }
            if date != r.original {
                let afterCutoff = task.effectiveKind != TaskKinds.study && date > WorkloadPlan.cutoff(task).startOfDay
                let beforePrep = task.preparationDate.map { date < $0.startOfDay } ?? false
                if date < today || afterCutoff || beforePrep {
                    status = "새 예정일은 오늘 이후이고 준비 시작일 이후, 시험일/공식 마감 날짜 이내여야 해요."
                    return
                }
            }
            let t = r.readTime()
            if !t.ok {
                status = "시작·종료 시각을 HH:mm으로 다르게 입력하세요. 종료가 더 이르면 다음 날로 계산해요."
                return
            }
            var edit = t.edit
            if var e = edit, let chosen = r.chosen, r.chosenMatches {
                if chosen.percent != p {
                    status = "진행률이 바뀌었습니다. 남은 시간에 맞춰 다시 시간표에서 선택하세요."
                    return
                }
                guard let source = model.moveSource(taskId: taskId, stepId: r.stepId), let clock = e.start else {
                    status = "원본 일정이 변경되었습니다."
                    return
                }
                let at = date.adding(seconds: clock)
                let check = model.moveCheck(source, at: at, minutes: TaskItem.remaining(chosen.originalMinutes, p), rest: chosen.rest)
                if !check.available {
                    status = "선택 시간이 변경되었습니다 · " + check.reason
                    return
                }
                e.minutes = chosen.originalMinutes
                edit = e
            }
            changes.append(ProgressChange(stepId: r.stepId, percent: p, plannedDate: date, timeEdit: edit, reason: r.reason))
        }
        if saving { return }
        saving = true
        let id = taskId
        model.run({ options in
            model.applyProgressDialog(id, changes, options: options)
        }, onFinish: { result in
            saving = false
            if result.succeeded {
                close()
            } else {
                status = result.message
            }
        })
    }
}

struct SchedProgressRowCard: View {
    @EnvironmentObject var dialogs: DialogCenter
    @Binding var row: SchedProgressRow
    var taskId: String
    var onMove: (SchedProgressRow) -> Void

    private var sliderBinding: Binding<Double> {
        Binding<Double>(get: {
            Double(row.percent ?? 0)
        }, set: { value in
            let text = String(Int(value.rounded()))
            if row.percentText != text { row.percentText = text }
        })
    }

    private var remainingText: String {
        guard let p = row.percent else { return "0~100을 입력하세요." }
        let t = row.readTime()
        if !t.ok { return "시작·종료 시각을 다르게 입력하세요. 종료가 더 이르면 다음 날로 계산해요." }
        let d = row.chosenMatches ? row.estimate : (t.edit?.minutes ?? row.estimate)
        let hint = t.edit.map { StudyTime.endHint($0) } ?? ""
        return "총 예상 \(WorkloadPlan.duration(d)) · 남은 \(WorkloadPlan.duration(TaskItem.remaining(d, p)))" + hint
    }

    var body: some View {
        FocusCard {
            Text(row.title)
                .ff(15, bold: true)
                .foregroundStyle(Theme.ink)
            if row.postponed > 0 {
                Text(PostponementLog.badge(row.postponed))
                    .ff(16, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
            FormField("완료한 비율 (%) · 0~100") {
                FocusTextField(placeholder: "", text: $row.percentText)
            }
            Slider(value: sliderBinding, in: 0...100, step: 1)
            Text(remainingText)
                .ff(12)
                .foregroundStyle(Theme.muted)
            FormField("남은 작업 예정 날짜") {
                DateInput(date: $row.date)
                    .disabled(row.percent == 100)
            }
            if row.hasTime {
                HStack(alignment: .top, spacing: 12) {
                    FormField(row.stepId != nil ? "공부 시작 (시:분, 선택)" : "공부 시작") {
                        TimeInput(minutes: $row.start, optional: row.stepId != nil)
                    }
                    FormField(row.stepId != nil ? "공부 종료 (시:분, 선택)" : "공부 종료") {
                        TimeInput(minutes: $row.end, optional: row.stepId != nil)
                    }
                }
            }
            FormField("미루는 이유 (선택)") {
                FocusTextField(placeholder: "", text: $row.reason)
            }
            if row.hasTime {
                Button("시간표에서 이동") {
                    onMove(row)
                }
                .focusButton()
            } else {
                Button("내일로 미루기") {
                    if row.percent != 100 {
                        let next = Date().startOfDay.addingDays(1)
                        row.date = next > row.original ? next : row.original.addingDays(1)
                    }
                }
                .focusButton()
            }
        }
    }
}

// MARK: - 공부 계획 일괄 편집 (§3.17)

struct SchedBulkTarget: Identifiable {
    var id: String
    var selection: ScheduleBatch.Selection
    var label: String
    var enabled: Bool
}

struct SchedBulkPreviewData: Identifiable {
    let id = UUID()
    var edits: [ScheduleBatch.Edit]
    var preview: ScheduleBatch.Preview
    var expected: [String: String]
}

struct BulkEditDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @Environment(\.dismiss) private var dismiss

    @State private var prepared = false
    @State private var targets: [SchedBulkTarget] = []
    @State private var checked: Set<String> = []
    @State private var shiftText = "0"
    @State private var priority = "유지"
    @State private var lockMode = "유지"
    @State private var result = ""
    @State private var preview: SchedBulkPreviewData?

    init() {}

    var body: some View {
        Group {
            if let data = preview {
                DialogFrame("일괄 편집 미리보기", width: 640) {
                    SchedBulkPreviewPanel(data: data, onCancel: {
                        preview = nil
                    }, onSaved: {
                        close()
                    })
                }
            } else {
                editForm
            }
        }
        .onAppear {
            prepare()
        }
    }

    private var editForm: some View {
        DialogFrame("공부 계획 일괄 편집", width: 610) {
            Text("선택한 공부 계획을 한 번에 수정합니다. 공식 시험·제출 시각은 바뀌지 않습니다.")
                .ff(13)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(targets) { t in
                HStack(alignment: .top, spacing: 8) {
                    SchedCheckBox(checked: checked.contains(t.id), enabled: t.enabled) {
                        toggle(t.id)
                    }
                    Text(t.label)
                        .ff(14)
                        .foregroundStyle(Theme.ink)
                        .opacity(t.enabled ? 1 : 0.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .onTapGesture {
                            if t.enabled { toggle(t.id) }
                        }
                }
                .padding(.vertical, 4)
            }
            if targets.isEmpty {
                Text("현재 탭에 편집할 미완료 공부 계획이 없습니다.")
                    .ff(14)
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 6) {
                Button("모두 선택") {
                    checked = Set(targets.filter { $0.enabled }.map { $0.id })
                }
                .focusButton()
                Button("선택 해제") {
                    checked = []
                }
                .focusButton()
            }
            .padding(.top, 8)
            FormField("날짜 이동 (일, -1은 하루 앞당김 / 0은 유지)") {
                FocusTextField(placeholder: "", text: $shiftText)
            }
            .padding(.top, 9)
            FormField("중요도 (시험/과제는 부모 전체에 적용)") {
                ScheduleChoiceMenu(options: ["유지"] + TaskPriority.all, selection: $priority, field: true, tint: { p in
                    p == "유지" ? Theme.ink : Theme.priority(p)
                })
            }
            FormField("자동 배치 설정") {
                ScheduleChoiceMenu(options: ["유지", "시간 고정", "고정 해제"], selection: $lockMode, field: true)
            }
            StatusText(text: result)
            SchedWideButton("변경 미리보기", role: .primary) {
                buildPreview()
            }
            SchedWideButton("닫기") {
                close()
            }
        }
    }

    private func toggle(_ id: String) {
        if checked.contains(id) {
            checked.remove(id)
        } else {
            checked.insert(id)
        }
    }

    private func close() {
        dismiss()
        dialogs.close()
    }

    private func prepare() {
        if prepared { return }
        prepared = true
        let q = model.scheduleQuery()
        let visible = model.activeTasks.filter { q.kindMatches($0.displayKind) && q.visibleTask($0) }
        let locked = model.focusLockedTaskId
        var list: [SchedBulkTarget] = []
        for target in ScheduleBatch.eligible(visible) {
            guard let t = visible.first(where: { $0.id == target.taskId }) else { continue }
            let step = t.step(target.stepId)
            var allowed = false
            if target.stepId == nil {
                allowed = q.visibleTask(t)
            } else if let step {
                allowed = q.planMatches(StudyPlanRow(task: t, step: step, day: step.plannedDate ?? WorkloadPlan.defaultDay(t)))
            }
            if !allowed { continue }
            let day = step?.plannedDate ?? WorkloadPlan.defaultDay(t)
            let times = StudyTime.times(t, step)
            let name = step.map { t.title + " · " + $0.title } ?? t.title
            let fixed = ScheduleConflicts.fixed(t, step) ? " · 고정" : ""
            let label = "\(name)  |  \(Fmt.md.string(from: day)) \(StudyTime.range(times.0, times.1))\(fixed)"
            list.append(SchedBulkTarget(id: ScheduleConflicts.key(t.id, step?.id), selection: target, label: label, enabled: locked != t.id))
        }
        targets = list
    }

    private func buildPreview() {
        result = ""
        guard let d = Int(shiftText.trimmingCharacters(in: .whitespacesAndNewlines)), d >= -365, d <= 365 else {
            result = "이동 날짜는 -365~365일로 입력하세요."
            return
        }
        let fixed: Bool? = lockMode == "유지" ? nil : lockMode == "시간 고정"
        let newPriority: String? = priority == "유지" ? nil : priority
        if d == 0 && fixed == nil && newPriority == nil {
            result = "변경할 항목을 지정하세요."
            return
        }
        let edits = targets.filter { checked.contains($0.id) && $0.enabled }.map { t in
            ScheduleBatch.Edit(target: t.selection, shiftDays: d, fixed: fixed, priority: newPriority)
        }
        let built = model.buildScheduleBatch(edits)
        guard let p = built.preview else {
            result = built.message
            return
        }
        preview = SchedBulkPreviewData(edits: edits, preview: p, expected: model.batchSignatures(p))
    }
}

/// 일괄 편집 미리보기 (shown in place of the edit form).
struct SchedBulkPreviewPanel: View {
    @EnvironmentObject var model: AppModel
    var data: SchedBulkPreviewData
    var onCancel: () -> Void
    var onSaved: () -> Void
    @State private var feedback = ""
    @State private var saving = false

    var body: some View {
        let changes = data.preview.changes
        let warnings = model.scheduleWarnings(data.preview.proposed)
        VStack(alignment: .leading, spacing: 8) {
            Text("\(changes.count)개 공부 계획")
                .ff(18, bold: true)
                .foregroundStyle(Theme.ink)
            ForEach(0..<changes.count, id: \.self) { i in
                Text(changes[i].describe())
                    .ff(13)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(0..<warnings.count, id: \.self) { i in
                Text("겹침: " + warnings[i].description)
                    .ff(12)
                    .foregroundStyle(Theme.errorInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            StatusText(text: feedback)
            SchedWideButton("이대로 저장", role: .primary) {
                apply()
            }
            .disabled(saving)
            SchedWideButton("취소") {
                onCancel()
            }
        }
    }

    private func apply() {
        if saving { return }
        saving = true
        let edits = data.edits
        let expected = data.expected
        model.run({ options in
            model.applyScheduleBatch(edits, expected: expected, options: options)
        }, onFinish: { result in
            saving = false
            if result.succeeded {
                onSaved()
            } else {
                feedback = result.message
            }
        })
    }
}

// MARK: - 중요 일정 (§3.5)

struct UrgentOverviewDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @Environment(\.dismiss) private var dismiss

    init() {}

    private var size: CGSize {
        let frame = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        return CGSize(width: min(1080, frame.width - 24), height: min(650, frame.height - 30))
    }

    var body: some View {
        let now = model.now
        let active = model.activeTasks.filter { !$0.isCompleted }
        let important = SchedUrgentData.important(active)
        let today = SchedUrgentData.today(active, now)
        let due = SchedUrgentData.due(active, now)
        let overdue = due.filter { WorkloadPlan.cutoff($0) <= now }.count
        let remain = WorkloadPlan.minutesOn(active, StudyTime.studyDay(now))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("중요 일정")
                        .ff(25, bold: true)
                        .foregroundStyle(Theme.ink)
                    Text(Fmt.widgetDate.string(from: now))
                        .ff(13)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Button("닫기") {
                    dismiss()
                    dialogs.close()
                }
                .focusButton()
                .keyboardShortcut(.cancelAction)
            }
            .padding(.bottom, 12)
            HStack(alignment: .top, spacing: 8) {
                SchedUrgentColumn(title: "중요한 할 일", color: Theme.errorInk, count: "\(important.count)개 · 높은 우선순위 포함") {
                    ForEach(important) { t in
                        SchedUrgentParentCard(task: t)
                    }
                    if important.isEmpty {
                        Text("중요한 미완료 일정이 없어요.").ff(13).foregroundStyle(Theme.muted)
                    }
                }
                SchedUrgentColumn(title: "오늘 해야 할 일", color: Theme.ink(TaskKinds.study), count: "\(today.count)개 · 남은 \(WorkloadPlan.duration(remain))") {
                    ForEach(today) { r in
                        SchedUrgentStudyCard(row: r)
                    }
                    if today.isEmpty {
                        Text("오늘 예정된 공부를 모두 끝냈어요.").ff(13).foregroundStyle(Theme.successInk)
                    }
                }
                SchedUrgentColumn(title: "3일 이내 마감 일정", color: Theme.tone(.orange), count: "\(due.count)개 · 기한 도달/초과 \(overdue)개") {
                    ForEach(due) { t in
                        SchedUrgentParentCard(task: t)
                    }
                    if due.isEmpty {
                        Text("3일 이내 마감 일정이 없어요.").ff(13).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(16)
        .frame(width: size.width, height: size.height)
        .background(Theme.canvas)
        .foregroundStyle(Theme.ink)
    }
}

enum SchedUrgentData {
    static func when(_ t: TaskItem) -> Date {
        t.effectiveKind == TaskKinds.study ? WorkloadPlan.defaultDay(t) : WorkloadPlan.cutoff(t)
    }

    static func important(_ active: [TaskItem]) -> [TaskItem] {
        active.filter { TaskPriority.important($0.priority) }.sorted { a, b in
            let ra = TaskPriority.rank(a.priority)
            let rb = TaskPriority.rank(b.priority)
            if ra != rb { return ra > rb }
            return when(a) < when(b)
        }
    }

    static func today(_ active: [TaskItem], _ now: Date) -> [StudyPlanRow] {
        StudyPlanRow.due(active, StudyTime.studyDay(now)).sorted { a, b in
            let ra = TaskPriority.rank(a.task.priority)
            let rb = TaskPriority.rank(b.task.priority)
            if ra != rb { return ra > rb }
            return WorkloadPlan.cutoff(a.task) < WorkloadPlan.cutoff(b.task)
        }
    }

    static func due(_ active: [TaskItem], _ now: Date) -> [TaskItem] {
        let limit = now.addingDays(3)
        return active.filter { $0.effectiveKind != TaskKinds.study && WorkloadPlan.cutoff($0) <= limit }.sorted { a, b in
            let ca = WorkloadPlan.cutoff(a)
            let cb = WorkloadPlan.cutoff(b)
            if ca != cb { return ca < cb }
            return TaskPriority.rank(a.priority) > TaskPriority.rank(b.priority)
        }
    }

    static func deadlineStatus(_ date: Date, _ now: Date) -> String {
        if date <= now { return "기한 도달 · 초과" }
        let hours = date.timeIntervalSince(now) / 3600
        if hours < 24 { return "\(max(1, Int(hours.rounded(.up))))시간 남음" }
        return "D-\(now.daysUntil(date))"
    }
}

/// ManagerSection panel with heading, count line and its own scroll.
struct SchedUrgentColumn<Content: View>: View {
    var title: String
    var color: Color
    var count: String
    @ViewBuilder var content: Content

    init(title: String, color: Color, count: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.color = color
        self.count = count
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .ff(17, bold: true)
                    .foregroundStyle(color)
                Text(count)
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 8)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.managerSection, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct SchedUrgentCardBox<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            content
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct SchedUrgentParentCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var task: TaskItem

    var body: some View {
        let now = model.now
        let study = task.effectiveKind == TaskKinds.study
        let when = SchedUrgentData.when(task)
        let postponed = PostponementLog.total(task)
        SchedUrgentCardBox {
            Text(TaskKinds.display(task.effectiveKind) + " · " + TaskPriority.display(task.priority))
                .ff(12, bold: TaskPriority.rank(task.priority) == 3)
                .foregroundStyle(Theme.priority(task.priority))
            Text(task.title)
                .ff(16, bold: true)
                .foregroundStyle(Theme.ink)
            if postponed > 0 {
                Text((task.steps.isEmpty ? "" : "전체 공부 · ") + PostponementLog.badge(postponed))
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
            if !task.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(task.subject).ff(12).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .center) {
                Text(study ? "\(Fmt.mdWeekday.string(from: when)) · \(task.overallProgress)%" : Fmt.monthDayTime.string(from: when))
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(badge(study, when, now))
                    .ff(21, bold: true)
                    .foregroundStyle(study ? Theme.ink : schedTone(TaskItem.urgencyColorKey(when.timeIntervalSince(now) / 86400)))
            }
            SchedUrgentParentExtra(task: task)
            HStack(spacing: 4) {
                Button("진행률") {
                    dialogs.open(.progress(taskId: task.id, stepId: nil))
                }
                .focusButton(size: 13, compact: true)
                Button("상세") {
                    dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                }
                .focusButton(size: 13, compact: true)
                if study {
                    Button("완료") {
                        let id = task.id
                        model.run { options in
                            model.setCompleted(id, true, options: options)
                        }
                    }
                    .focusButton(size: 13, compact: true)
                }
            }
            .padding(.top, 6)
        }
    }

    private func badge(_ study: Bool, _ when: Date, _ now: Date) -> String {
        if study {
            return StudyTime.dday(StudyTime.displayDay(task, nil, when, now), now)
        }
        return SchedUrgentData.deadlineStatus(when, now)
    }
}

struct SchedUrgentParentExtra: View {
    var task: TaskItem

    var body: some View {
        if task.effectiveKind == TaskKinds.study {
            if let s = task.startTime {
                Text(StudyTime.range(Int(s.timeOfDaySeconds), Int(task.deadline.timeOfDaySeconds)))
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
        } else {
            Text("공부 진행 \(task.overallProgress)%" + (task.steps.isEmpty ? "" : " · \(task.stepText)"))
                .ff(12)
                .foregroundStyle(Theme.muted)
            if let goal = task.goalDeadline {
                Text("내 목표 \(Fmt.monthDayTime.string(from: goal))")
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

struct SchedUrgentStudyCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var row: StudyPlanRow

    var body: some View {
        let now = model.now
        let report = StudyTime.displayDay(row.task, row.step, row.day, now)
        SchedUrgentCardBox {
            HStack(alignment: .top, spacing: 6) {
                SchedCheckBox(checked: false, help: "오늘 공부 완료") {
                    complete()
                }
                .padding(.top, 2)
                Text(row.title)
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.ink)
            }
            HStack(alignment: .center) {
                Text("\(Fmt.md.string(from: row.day)) · \(row.percent)%")
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(StudyTime.dday(report, now))
                    .ff(21, bold: true)
                    .foregroundStyle(schedDdayColor(report, now))
            }
            if let step = row.step, let s = step.plannedStart, let e = step.plannedEnd {
                Text(StudyTime.range(s, e)).ff(12).foregroundStyle(Theme.muted)
            }
            if row.postponedCount > 0 {
                Text(PostponementLog.badge(row.postponedCount))
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
            Text("남은 \(WorkloadPlan.duration(row.minutes)) · \(TaskPriority.display(row.task.priority))")
                .ff(12)
                .foregroundStyle(Theme.muted)
            Button("진행률 / 날짜") {
                dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id))
            }
            .focusButton(size: 13, compact: true)
            .padding(.top, 6)
        }
    }

    private func complete() {
        let taskId = row.task.id
        let day = row.day
        if let step = row.step {
            let stepId = step.id
            model.run { options in
                model.setStepCompleted(taskId, stepId, true, options: options)
            }
        } else if row.task.effectiveKind == TaskKinds.study {
            model.run { options in
                model.setCompleted(taskId, true, options: options)
            }
        } else {
            model.run { options in
                model.applyProgress(taskId, [ProgressChange(stepId: nil, percent: 100, plannedDate: day)], options: options)
            }
        }
    }
}

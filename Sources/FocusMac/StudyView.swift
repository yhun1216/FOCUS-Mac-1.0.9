import SwiftUI
import FocusCore

// Agent D: 공부 관리 page (inv-manager §3), the risk badge and the study dialogs
// (마감 위험도, 시험기간 모드, 과목별 공부목표, 과목 및 별칭, 과목 공부 기록).

// MARK: - RiskBadge (label "마감 위험도" + number tinted by level)

/// Button content used by the today tab, the study tools row and the rail.
/// Number = level-3 + level-2 warnings; colour UrgencyRed / RiskAmber / UrgencyGreen.
struct RiskBadgeLabel: View {
    var title: String = "마감 위험도"
    @EnvironmentObject var model: AppModel

    var body: some View {
        let counts = model.planningRiskCounts()
        let status = model.planningRiskStatus()
        let color = PlanningInk.color(DisplayRules.riskBadgeColor(critical: counts.critical, tight: counts.tight))
        HStack(spacing: 5) {
            Text(title)
            Text("\(counts.critical + counts.tight)")
                .ff(13, bold: true)
                .foregroundStyle(color)
        }
        .help(status)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status)
    }
}

// MARK: - 공부 관리 page

struct StudyView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared
    @State private var width: CGFloat = 800

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                tools
                kindTabs
                cards
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(widthReader)
        }
    }

    private var widthReader: some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { width = geo.size.width }
                .onChange(of: geo.size.width) { _, w in width = w }
        }
    }

    private var tools: some View {
        PlanningFlow(spacing: 6) {
            Button("과목별 공부목표") { dialogs.open(.subjectGoals) }
                .focusButton()
            Button("공부 불가 시간") { dialogs.open(.unavailable) }
                .focusButton()
            Button("오늘 목표") { model.openTodayGoals() }
                .focusButton()
            Button(model.examMode ? "시험기간 모드 ON" : "시험기간 모드") { dialogs.open(.examMode) }
                .focusButton()
            Button {
                dialogs.open(.risk)
            } label: {
                RiskBadgeLabel()
            }
            .focusButton()
        }
        .padding(.bottom, 4)
    }

    private var kindTabs: some View {
        HStack(spacing: 3) {
            ForEach(TaskKinds.scheduleOrder, id: \.self) { kind in
                SheetTab(selected: state.studyKind == kind, palette: SheetPalette.forKind(kind), action: {
                    state.studyKind = kind
                }) {
                    Text(TaskKinds.display(kind))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var studyTasks: [TaskItem] {
        let kind = state.studyKind
        let list = model.activeTasks.filter { $0.countsAsStudy && $0.effectiveKind == kind }
        return list.sorted { a, b in
            if a.isCompleted != b.isCompleted { return !a.isCompleted }
            let ca = WorkloadPlan.cutoff(a)
            let cb = WorkloadPlan.cutoff(b)
            if ca != cb { return ca < cb }
            return a.title.localizedCompare(b.title) == .orderedAscending
        }
    }

    @ViewBuilder
    private var cards: some View {
        let list = studyTasks
        if list.isEmpty {
            Text("등록된 일정 없음").ff(13).foregroundStyle(Theme.muted)
        } else {
            let columns = width >= 670 ? 2 : 1
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), alignment: .leading, spacing: 10) {
                ForEach(list) { task in
                    StudyTaskCard(task: task)
                }
            }
        }
    }
}

/// Card of the study page (CategoryRow, padding 8).
private struct StudyTaskCard: View {
    var task: TaskItem
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        let kind = task.effectiveKind
        let deadline = WorkloadPlan.cutoff(task)
        let state = task.isCompleted ? "완료" : StudyTime.dday(deadline, model.now)
        let subject = task.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        CategoryRow(kind: kind, padding: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(task.title).ff(16, bold: true).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text("\(task.overallProgress)%").ff(16, bold: true).foregroundStyle(Theme.ink(kind))
            }
            Text("\(Fmt.monthDayTime.string(from: deadline)) · \(state)" + (subject.isEmpty ? "" : " · " + subject))
                .ff(12)
                .foregroundStyle(Theme.muted)
            if kind != TaskKinds.study {
                DeadlineProgressPair(task: task, now: model.now)
                    .padding(.vertical, 3)
            } else {
                Battery(level: Double(task.overallProgress) / 100, color: Theme.ink(kind), height: 6)
                    .padding(.top, 8)
                    .padding(.bottom, 7)
            }
            HStack(spacing: 9) {
                FocusLink(kind == TaskKinds.study ? "상세 수정" : "세부계획 세우기") {
                    if kind == TaskKinds.study {
                        dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                    } else {
                        dialogs.open(.planHub(taskId: task.id))
                    }
                }
                FocusLink("진행률 수정") {
                    dialogs.open(.progress(taskId: task.id, stepId: nil))
                }
                .disabled(task.isCompleted)
            }
        }
    }
}

// MARK: - 마감 위험도 dialog (unpaged risk cards, width 660)

struct RiskDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        DialogFrame("마감 위험도", width: 660) {
            PlanningRiskList {
                dialogs.close()
                model.page = .timetable
            }
        }
    }
}

/// Risk sheet content: empty text, "일정 재배치" and every risk card (sorted like Windows).
struct PlanningRiskList: View {
    var onReschedule: () -> Void
    @EnvironmentObject var model: AppModel

    var body: some View {
        let risks = model.planningSortedRisks()
        VStack(alignment: .leading, spacing: 7) {
            if risks.isEmpty {
                Text("현재 감지된 마감 위험이 없어요.").ff(15, bold: true).foregroundStyle(Theme.ink)
            }
            Button("일정 재배치", action: onReschedule)
                .focusButton()
            ForEach(risks, id: \.task.id) { risk in
                PlanningRiskCard(risk: risk)
            }
        }
    }
}

/// One risk card (Card with a 3px kind-ink left border on the kind section).
struct PlanningRiskCard: View {
    var risk: FocusRisk.Warning
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        let task = risk.task
        let cutoff = WorkloadPlan.cutoff(task)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(task.title).ff(18, bold: true).foregroundStyle(Theme.ink)
                Text(DisplayRules.riskState(risk.level))
                    .ff(14, bold: true)
                    .foregroundStyle(PlanningInk.color(DisplayRules.riskStateColor(risk.level)))
            }
            .padding(.bottom, 5)
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                Text(countdown(cutoff, context.date)).ff(14, bold: true).foregroundStyle(Theme.ink)
            }
            Text(Fmt.ymd.string(from: cutoff) + " " + Fmt.time.string(from: cutoff)).ff(13, bold: true).foregroundStyle(Theme.ink)
            Text(risk.message).ff(13).foregroundStyle(Theme.muted)
            AddLine(label: "해당 일정 남은 공부", value: ownText(task))
            if let available = risk.available {
                AddLine(label: "확보 가능한 공부시간", value: WorkloadPlan.duration(available))
            }
            if let required = risk.required, let available = risk.available, required > available {
                AddLine(label: "부족한 가용시간", value: WorkloadPlan.duration(required - available), color: Theme.errorInk)
            }
            FocusLink("세부계획 확인") {
                dialogs.open(.planHub(taskId: task.id))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .padding(.leading, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.section(task.displayKind), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.ink(task.effectiveKind)).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.ink(task.effectiveKind), lineWidth: 1))
    }

    private func countdown(_ due: Date, _ now: Date) -> String {
        let text = DeadlineCountdown.format(due, now)
        return due > now ? "마감까지 " + text : text
    }

    private func ownText(_ task: TaskItem) -> String {
        let remaining = task.remainingEstimatedMinutes
        if FocusRisk.hasMissingEstimate(task) {
            return remaining > 0 ? WorkloadPlan.duration(remaining) + " + 미설정" : "미설정"
        }
        return WorkloadPlan.duration(remaining)
    }
}

// MARK: - 시험기간 모드 (width 440)

struct ExamModeDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var loaded = false
    @State private var enabled = false
    @State private var start = Date().startOfDay
    @State private var end = Date().startOfDay.addingDays(14)
    @State private var status = ""

    var body: some View {
        DialogFrame("시험기간 모드", width: 440) {
            PlanningCheck("시험기간 우선 추천", isOn: $enabled, size: 15)
            FormField("시작") {
                DateInput(date: requiredDate($start))
            }
            .padding(.top, 6)
            FormField("종료") {
                DateInput(date: requiredDate($end))
            }
            Text("시험 준비 추천을 우선 표시합니다. 확정 일정이나 마감 위험도 계산은 변경하지 않습니다.")
                .ff(13)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            StatusText(text: status)
            PlanningWideButton("저장", primary: true, action: save)
        }
        .onAppear {
            if loaded { return }
            loaded = true
            enabled = model.prefs.examPeriodEnabled
            start = (model.prefs.examPeriodStart ?? Date()).startOfDay
            end = (model.prefs.examPeriodEnd ?? Date().addingDays(14)).startOfDay
        }
    }

    private func save() {
        if end < start {
            status = "기간을 확인하세요."
            return
        }
        if let error = model.setExamPeriod(enabled: enabled, start: start, end: end) {
            status = error
            return
        }
        dialogs.close()
    }
}

// MARK: - 과목별 공부목표 (470) / 과목별 목표 설정 (430)

struct SubjectGoalsDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var editing = false
    @State private var inputs: [String: String] = [:]
    @State private var status = ""

    private var day: Date { StudyTime.studyDay(Date()) }

    var body: some View {
        DialogFrame(editing ? "과목별 목표 설정" : "과목별 공부목표", width: editing ? 430 : 470) {
            if editing {
                editor
            } else {
                overview
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        let credit = StudyJournal.creditedBySubject(model.tasks, day)
        let goals = model.prefs.goalsOn(day)
        let names = planningDistinct(model.subjects + Array(goals.keys) + Array(credit.keys)).sorted()
        if let period = AcademicProfile.period(model.prefs, day) {
            Text(period.title + " · " + (period.vacation ? "방학 목표" : "학기 목표"))
                .ff(13, bold: true)
                .foregroundStyle(Theme.ink(TaskKinds.study))
        }
        ForEach(names, id: \.self) { subject in
            goalRow(subject, goal: goals[subject] ?? 0, done: credit[subject] ?? 0)
        }
        if names.isEmpty {
            Text("등록된 과목 없음").ff(14).foregroundStyle(Theme.muted)
        }
        PlanningWideButton("목표 설정", primary: true) { beginEdit() }
            .padding(.top, 8)
        PlanningWideButton("과목 및 별칭 관리") { dialogs.open(.subjectAliases) }
        PlanningWideButton("닫기") { dialogs.close() }
    }

    private func goalRow(_ subject: String, goal: Int, done: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(subject).ff(15, bold: true).foregroundStyle(Theme.ink)
                Spacer()
                Text(goal > 0 ? "\(WorkloadPlan.duration(done)) / \(WorkloadPlan.duration(goal))" : "\(WorkloadPlan.duration(done)) · 미설정")
                    .ff(13)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 7)
            .padding(.bottom, 3)
            if goal > 0 {
                Battery(level: min(1, max(0, Double(done) / Double(goal))), color: Theme.accent, height: 5)
                    .padding(.top, 3)
                    .padding(.bottom, 6)
            }
        }
    }

    private var editNames: [String] {
        model.subjects.sorted()
    }

    @ViewBuilder
    private var editor: some View {
        ForEach(editNames, id: \.self) { subject in
            FormField(subject + " (분)") {
                FocusTextField(placeholder: "0", text: inputBinding(subject))
            }
        }
        StatusText(text: status)
        PlanningWideButton("저장", primary: true, action: saveGoals)
        PlanningWideButton("취소") {
            editing = false
            status = ""
        }
    }

    private func inputBinding(_ subject: String) -> Binding<String> {
        Binding(get: { inputs[subject] ?? "0" }, set: { inputs[subject] = $0 })
    }

    private func beginEdit() {
        let goals = model.prefs.goalsOn(day)
        var map: [String: String] = [:]
        for s in editNames {
            map[s] = String(goals[s] ?? 0)
        }
        inputs = map
        status = ""
        editing = true
    }

    private func saveGoals() {
        var next = model.prefs.goalsOn(day)
        for subject in editNames {
            let text = (inputs[subject] ?? "0").trimmingCharacters(in: .whitespaces)
            guard let n = Int(text), n >= 0, n <= 1440 else {
                status = "0~1440분으로 입력하세요."
                return
            }
            if n == 0 {
                next[subject] = nil
            } else {
                next[subject] = n
            }
        }
        if let error = model.setSubjectGoals(next, on: day) {
            status = error
            return
        }
        editing = false
        status = ""
    }
}

// MARK: - 과목 및 별칭 (450×550)

struct SubjectAliasesDialog: View {
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var alias = ""
    @State private var status = ""

    var body: some View {
        DialogFrame("과목 및 별칭", width: 450) {
            FormField("과목 이름") {
                FocusTextField(placeholder: "예: 일반물리학", text: $name)
            }
            FormField("별칭 (예: 일물, 공수)") {
                FocusTextField(placeholder: "비우면 과목 이름", text: $alias)
            }
            PlanningWideButton("등록", primary: true, action: register)
            StatusText(text: status, success: status == "저장했습니다.")
            let pairs = model.prefs.subjectAliases.keys.sorted()
            ForEach(pairs, id: \.self) { key in
                HStack {
                    Text(key + " → " + (model.prefs.subjectAliases[key] ?? "")).ff(13).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("삭제") {
                        model.removeAlias(key)
                        status = "저장했습니다."
                    }
                    .focusButton(.danger, compact: true)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func register() {
        let n = name
        let a = alias
        model.run({ options in
            model.setAlias(alias: a, subject: n, options: options)
        }, onFinish: { result in
            if !result.message.isEmpty {
                status = result.message
            }
        })
    }
}

// MARK: - {subject} · 공부 기록 (500×620)

struct SubjectHistoryDialog: View {
    let subject: String
    /// Optional record range set by the caller before opening (default: all records → now).
    static var range: (start: Date, end: Date)?

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var visible = 40
    @State private var deleting: FocusRecord? = nil

    init(subject: String) {
        self.subject = subject
    }

    var body: some View {
        DialogFrame(subject + " · 공부 기록", width: 500) {
            content
        }
        .alert("기록 삭제", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { record in
            Button("예") { model.deleteFocusRecord(record.id) }
            Button("아니요", role: .cancel) {}
        } message: { _ in
            Text("이 공부 기록 전체를 삭제할까요?")
        }
    }

    private var bounds: (start: Date, end: Date) {
        if let r = SubjectHistoryDialog.range { return r }
        let b = FocusRecordGroups.bounds(model.prefs.focusRecords, Date(), .all)
        return (b.start, b.end)
    }

    @ViewBuilder
    private var content: some View {
        let b = bounds
        let summary = FocusRecordGroups.summaries(model.prefs.focusRecords, b.start, b.end)
            .first { $0.subject.caseInsensitiveCompare(subject) == .orderedSame }
        if let summary {
            let ordered = FocusRecordGroups.slices(summary.records, b.start, b.end).sorted { x, y in
                if x.day != y.day { return x.day > y.day }
                return x.start > y.start
            }
            let shown = Array(ordered.prefix(visible))
            let days = uniqueDays(shown)
            Text(WorkloadPlan.duration(summary.minutes)).ff(25, bold: true).foregroundStyle(Theme.ink)
            ForEach(days, id: \.self) { day in
                Text(Fmt.mdWeekday.string(from: day)).ff(15, bold: true).foregroundStyle(Theme.ink)
                    .padding(.top, 12)
                    .padding(.bottom, 5)
                ForEach(shown.filter { $0.day == day }, id: \.start) { slice in
                    sliceCard(slice)
                }
            }
            if ordered.count > visible {
                PlanningWideButton("더 보기 (\(ordered.count - visible)개)") { visible += 40 }
            }
        } else {
            Text("이 기간에 기록이 없어요.").ff(14).foregroundStyle(Theme.muted)
        }
    }

    private func uniqueDays(_ list: [FocusRecordGroups.Slice]) -> [Date] {
        var result: [Date] = []
        for s in list where !result.contains(s.day) {
            result.append(s.day)
        }
        return result
    }

    private func sliceCard(_ slice: FocusRecordGroups.Slice) -> some View {
        let record = slice.record
        let minutes = Int(slice.end.timeIntervalSince(slice.start) / 60)
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 2) {
            Text(title.isEmpty ? "공부" : record.title).ff(14, bold: true).foregroundStyle(Theme.ink)
            Text("\(Fmt.monthDayTime.string(from: slice.start)) – \(Fmt.monthDayTime.string(from: slice.end)) · \(WorkloadPlan.duration(minutes))")
                .ff(12)
                .foregroundStyle(Theme.muted)
            HStack(spacing: 9) {
                FocusLink("수정") { dialogs.open(.focusRecord(recordId: record.id)) }
                FocusLink("삭제") { deleting = record }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sectionFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.bottom, 5)
    }
}

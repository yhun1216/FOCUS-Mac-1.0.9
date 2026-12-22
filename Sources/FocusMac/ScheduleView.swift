import SwiftUI
import FocusCore

// 일정 관리 (inv-manager §2): kind index tabs, scope line, toolbar, paged kind
// sections with TaskScheduleCard / StudyPlanCard (ManagerWindow CreateRow / CreateStudyRow).

struct ScheduleView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var state = ScheduleState.shared

    init() {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScheduleTopRow(state: state)
            ScheduleScopeLine(state: state)
            ScheduleControlRow(state: state)
            ScheduleListArea(state: state)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: model.todayStudyDay) { _, day in
            if state.followToday && !state.showAll && state.listDay != day {
                state.setScope(all: false, day: day)
            }
        }
        .task(id: state.search) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            if state.query != state.search {
                state.query = state.search
            }
        }
    }
}

// MARK: - Row 1: kind tabs · 일괄 편집 · 검색

struct ScheduleTopRow: View {
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject var state: ScheduleState

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 0) {
                tabs
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 6) {
                tabs
                actions
            }
        }
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(TaskKinds.displayOrder, id: \.self) { k in
                SheetTab(selected: state.kind == k, palette: SheetPalette.forKind(k), action: {
                    state.kind = k
                    state.page = 0
                }) {
                    Text(TaskKinds.display(k))
                }
            }
        }
        .fixedSize()
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button("일괄 편집") {
                dialogs.open(.bulkEdit)
            }
            .focusButton(size: 14, compact: true)
            ScheduleSearchBox(text: $state.search)
        }
        .fixedSize()
        .onChange(of: state.search) { _, _ in
            state.page = 0
        }
    }
}

struct ScheduleSearchBox: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            TextField("검색", text: $text)
                .textFieldStyle(.plain)
                .font(MacAppearance.controlFont(13))
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("검색어 지우기")
            }
        }
        .padding(.horizontal, 9)
        .frame(width: 150, height: 34)
        .macField(focused: focused)
        .help("일정 이름, 과목, 세부 계획 검색")
        .accessibilityLabel("일정 검색")
    }
}

// MARK: - Scope line (ScopeTitle · DateText · ClockText · Summary)

struct ScheduleScopeLine: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: ScheduleState

    var body: some View {
        let now = model.now
        let day = StudyTime.studyDay(now)
        let counts = StudyPlanRow.todayCounts(model.tasks, day)
        let remain = WorkloadPlan.minutesOn(model.activeTasks, day)
        SchedFlowLayout(spacing: 8, lineSpacing: 2) {
            Text(state.scopeTitle)
                .ff(15, bold: true)
                .foregroundStyle(Theme.ink)
            Text(Fmt.widgetDate.string(from: now))
                .ff(15)
                .foregroundStyle(Theme.muted)
            Text(Fmt.timeSeconds.string(from: now))
                .ff(15, bold: true)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            Text("오늘 완료 \(counts.done)/\(counts.total)   ·   오늘 남은 예상 \(WorkloadPlan.duration(remain))")
                .ff(15)
                .foregroundStyle(Theme.muted)
                .padding(.leading, 10)
        }
        .padding(.top, 7)
    }
}

// MARK: - Row 2: 오늘 공부 종료 · 공부 불가 시간 · 날짜 · 오늘 · 전체 일정 · 상태 · 완료 항목 정리 · + 추가

struct ScheduleControlRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject var state: ScheduleState

    private var dateBinding: Binding<Date?> {
        Binding<Date?>(get: {
            state.showAll ? nil : state.listDay
        }, set: { value in
            if let d = value {
                state.followToday = d.startOfDay == StudyTime.studyDay(Date())
                state.setScope(all: false, day: d)
            } else {
                state.setScope(all: true)
            }
        })
    }

    private var filterBinding: Binding<String> {
        Binding<String>(get: {
            state.filterName
        }, set: { value in
            state.filter = ScheduleState.filterNames.firstIndex(of: value) ?? 0
            state.page = 0
        })
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            SchedFlowLayout(spacing: 4, lineSpacing: 4) {
                Button("오늘 공부 종료") {
                    model.scheduleEndStudy(dialogs)
                }
                .focusButton(.burgundy, size: 14)
                Button("공부 불가 시간") {
                    dialogs.open(.unavailable)
                }
                .focusButton(.availability, size: 14)
                DateInput(date: dateBinding, optional: true, placeholder: "날짜 선택")
                    .help("날짜를 선택하면 해당 날짜의 일정만 표시합니다. 전체 일정으로 날짜 필터를 해제합니다.")
                Button("오늘") {
                    state.followToday = true
                    state.setScope(all: false, day: StudyTime.studyDay(Date()))
                }
                .focusButton(state.todayActive ? .scope : .normal, size: 14)
                Button("전체 일정") {
                    state.setScope(all: true)
                }
                .focusButton(state.showAll ? .scope : .normal, size: 14)
                ScheduleChoiceMenu(options: ScheduleState.filterNames, selection: filterBinding, width: 120)
                Button("완료 항목 정리") {
                    let r = model.clearCompleted()
                    if !r.succeeded && !r.message.isEmpty {
                        state.setStatus(r.message, error: true)
                    }
                }
                .focusButton(.clear, size: 14)
                .help("완료한 항목을 목록에서 보관 처리합니다. 완료 기록은 삭제하지 않습니다.")
            }
            Button("+ 추가") {
                let d = model.scheduleAddDefaults()
                dialogs.open(.add(kind: d.kind, day: d.day))
            }
            .focusButton(.primary, size: 14)
            .help("일정 추가 (⌘N)")
            .keyboardShortcut("n", modifiers: .command)
        }
        .padding(.top, 8)
    }
}

// MARK: - List, pager, status, undo hint

struct ScheduleListArea: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: ScheduleState

    var body: some View {
        let q = model.scheduleQuery(state)
        let entries = q.entries()
        let cap = q.capacity(columns: state.columns)
        let pages = max(1, (entries.count + cap - 1) / cap)
        let page = min(max(0, state.page), pages - 1)
        let slice = Array(entries.dropFirst(page * cap).prefix(cap))
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            Color.clear.frame(height: 0).id("scheduleTop")
                            ScheduleSections(entries: slice, all: entries, query: q, columns: state.columns)
                        }
                        .padding(.top, 8)
                        .padding(.trailing, 4)
                    }
                    .onChange(of: state.page) { _, _ in
                        proxy.scrollTo("scheduleTop", anchor: .top)
                    }
                    .onChange(of: state.kind) { _, _ in
                        proxy.scrollTo("scheduleTop", anchor: .top)
                    }
                }
                .onAppear {
                    state.updateColumns(geo.size.width)
                }
                .onChange(of: geo.size.width) { _, w in
                    state.updateColumns(w)
                }
            }
            Pager(page: pageBinding(page: page, pages: pages), pages: pages, count: entries.count, centered: true)
            ScheduleFooter(state: state)
        }
    }

    private func pageBinding(page: Int, pages: Int) -> Binding<Int> {
        Binding<Int>(get: {
            page
        }, set: { value in
            state.page = max(0, min(pages - 1, value))
        })
    }
}

struct ScheduleFooter: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: ScheduleState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !state.status.isEmpty {
                Text(state.status)
                    .ff(13)
                    .foregroundStyle(state.statusError ? Theme.errorInk : Theme.successInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.canUndo, let label = model.undoLabel {
                Text("실행 취소: \(label) (⌘Z)")
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.top, 2)
    }
}

struct ScheduleGroup: Identifiable {
    var kind: String
    var items: [ScheduleEntry]
    var id: String { kind }
}

struct ScheduleSections: View {
    var entries: [ScheduleEntry]
    var all: [ScheduleEntry]
    var query: ScheduleQuery
    var columns: Int

    var body: some View {
        if all.isEmpty {
            Text(query.filter == 4 ? "보관된 일정 없음" : "표시할 일정 없음")
                .ff(14)
                .foregroundStyle(Theme.muted)
                .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups()) { g in
                    ScheduleSectionPanel(kind: g.kind, total: all.filter { $0.kind == g.kind }.count, entries: g.items, query: query, columns: columns)
                }
            }
        }
    }

    private func groups() -> [ScheduleGroup] {
        var result: [ScheduleGroup] = []
        for e in entries {
            if let i = result.firstIndex(where: { $0.kind == e.kind }) {
                result[i].items.append(e)
            } else {
                result.append(ScheduleGroup(kind: e.kind, items: [e]))
            }
        }
        return result
    }
}

/// Section panel: Card background, radius 7, top border 2 px in kind ink, padding 7.
struct ScheduleSectionPanel: View {
    var kind: String
    var total: Int
    var entries: [ScheduleEntry]
    var query: ScheduleQuery
    var columns: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(TaskKinds.display(kind))
                    .ff(17, bold: true)
                    .foregroundStyle(Theme.ink(kind))
                Text("  \(total)")
                    .ff(13)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.leading, 1)
            .padding(.bottom, 5)
            ScheduleCardGrid(entries: entries, columns: columns, query: query)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75).allowsHitTesting(false))
        .padding(.bottom, 6)
    }
}

struct ScheduleRowChunk: Identifiable {
    var id: String
    var items: [ScheduleEntry]
}

/// ScheduleCardPanel: 2 columns at ≥ 670 px, gap 10, rows take the tallest card's height.
struct ScheduleCardGrid: View {
    var entries: [ScheduleEntry]
    var columns: Int
    var query: ScheduleQuery

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(chunks()) { row in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(row.items) { e in
                        ScheduleEntryCard(entry: e, query: query)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    if row.items.count < columns && !row.items.contains(where: { isOfficial($0) }) {
                        ForEach(0..<(columns - row.items.count), id: \.self) { _ in
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 0)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func isOfficial(_ entry: ScheduleEntry) -> Bool {
        guard let kind = entry.task?.effectiveKind else { return false }
        return kind == TaskKinds.exam || TaskKinds.deadlineOnly(kind)
    }
    private func chunks() -> [ScheduleRowChunk] {
        let n = max(1, columns)
        var result: [ScheduleRowChunk] = []
        var pending: [ScheduleEntry] = []
        func flush() {
            if !pending.isEmpty {
                result.append(ScheduleRowChunk(id: pending.map { $0.id }.joined(separator: "|"), items: pending))
                pending = []
            }
        }
        for e in entries {
            if isOfficial(e) {
                flush()
                result.append(ScheduleRowChunk(id: e.id, items: [e]))
            } else {
                pending.append(e)
                if pending.count == n { flush() }
            }
        }
        flush()
        return result
    }
}

struct ScheduleEntryCard: View {
    var entry: ScheduleEntry
    var query: ScheduleQuery

    var body: some View {
        if let task = entry.task {
            TaskScheduleCard(task: task, plans: query.visiblePlans(task), fill: true)
        } else if let record = entry.record {
            StudyPlanCard(plan: record, nested: false, fill: true)
        }
    }
}

// MARK: - Task card (CreateRow)

struct TaskScheduleCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var task: TaskItem
    var plans: [StudyPlanRow]?
    var fill: Bool
    @State private var confirmDelete = false

    init(task: TaskItem, plans: [StudyPlanRow]? = nil, fill: Bool = false) {
        self.task = task
        self.plans = plans
        self.fill = fill
    }

    private var studyOnly: Bool { task.effectiveKind == TaskKinds.study }
    private var ink: Color { Theme.ink(task.displayKind) }

    var body: some View {
        SchedKindRow(kind: task.displayKind, padding: 7, fill: fill) {
            header
            priorityLine
            if studyOnly {
                SchedTaskStudyLines(task: task)
            } else {
                SchedTaskDeadlineLines(task: task)
            }
            SchedTaskInfoLines(task: task)
            if !task.notes.isEmpty {
                FocusLink("📝 메모") {
                    dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                }.help(task.notes).disabled(task.archived)
            }
            actions
            if !studyOnly && (!task.archived || !task.steps.isEmpty) {
                SchedTaskPlanSection(task: task, plans: plans ?? model.scheduleQuery().visiblePlans(task))
            }
        }
        .alert("일정 삭제", isPresented: $confirmDelete) {
            Button("예", role: .destructive) {
                let r = model.deleteTask(task.id)
                if !r.succeeded && !r.message.isEmpty {
                    ScheduleState.shared.setStatus(r.message, error: true)
                }
            }
            Button("아니요", role: .cancel) {}
        } message: {
            Text("'\(task.title)' 일정을 삭제할까요?")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 5) {
            SchedCheckBox(checked: task.isCompleted, enabled: !task.archived, help: "완료 처리") {
                let id = task.id
                let done = !task.isCompleted
                model.scheduleRun { options in
                    model.setCompleted(id, done, options: options)
                }
            }
            .padding(.top, 2)
            Text(task.title)
                .ff(16, bold: true)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .help(task.title)
            Spacer(minLength: 8)
            Text("\(task.overallProgress)%")
                .ff(14, bold: true)
                .foregroundStyle(ink)
        }
        .padding(.bottom, 4)
    }

    private var priorityLine: some View {
        let subject = task.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = (subject.isEmpty ? "" : task.subject + " · ") + "우선순위 " + TaskPriority.display(task.priority)
        return Text(text)
            .ff(12, bold: TaskPriority.rank(task.priority) == 3)
            .foregroundStyle(Theme.priority(task.priority))
    }

    private var actions: some View {
        SchedFlowLayout(spacing: 9, lineSpacing: 2) {
            if task.archived {
                FocusLink("보관 해제") {
                    let r = model.restoreArchived(task.id)
                    if !r.succeeded && !r.message.isEmpty {
                        ScheduleState.shared.setStatus(r.message, error: true)
                    }
                }
            } else {
                FocusLink("진행률") {
                    dialogs.open(.progress(taskId: task.id, stepId: nil))
                }
                .disabled(task.isCompleted)
                FocusLink("수정") {
                    dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                }
            }
            FocusLink("삭제") {
                confirmDelete = true
            }
        }
        .padding(.top, 4)
    }
}

/// 공부 (해야 할 일) lines: date/time, D-day and 배정.
struct SchedTaskStudyLines: View {
    @EnvironmentObject var model: AppModel
    var task: TaskItem

    var body: some View {
        let now = model.now
        let day = WorkloadPlan.defaultDay(task)
        let report = StudyTime.displayDay(task, nil, day, now)
        VStack(alignment: .leading, spacing: 3) {
            Text(dateText(day))
                .ff(14, bold: true)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 0) {
                Text(StudyTime.dday(report, now) + "  ")
                    .ff(12, bold: true)
                    .foregroundStyle(schedDdayColor(report, now))
                if StudyTime.slotMinutes(task) > 0 {
                    Text("배정 " + StudyTime.slotLabel(task))
                        .ff(12)
                        .foregroundStyle(Theme.ink(task.displayKind))
                }
            }
        }
    }

    private func dateText(_ day: Date) -> String {
        var text = Fmt.mdWeekday.string(from: day)
        if let s = task.startTime {
            text += " · " + StudyTime.range(Int(s.timeOfDaySeconds), Int(task.deadline.timeOfDaySeconds))
        }
        return text
    }
}

/// Exam / assignment / project lines: schedule text, 준비·공부 예정, live phase, batteries.
struct SchedTaskDeadlineLines: View {
    @EnvironmentObject var model: AppModel
    var task: TaskItem

    var body: some View {
        let cd = Display.countdown(task, now: model.now, startWaitMinutes: model.prefs.startWaitMinutes)
        let tone = Theme.tone(cd.tone)
        VStack(alignment: .leading, spacing: 3) {
            Text(scheduleText)
                .ff(13, bold: true)
                .foregroundStyle(Theme.ink)
            if !extraText.isEmpty {
                Text(extraText)
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(cd.phase)
                    .ff(12)
                    .foregroundStyle(Theme.muted)
                Text(cd.dayText)
                    .ff(12, bold: true)
                    .foregroundStyle(tone)
                    .padding(.horizontal, 6)
                Text(cd.remainingText)
                    .ff(13, bold: true)
                    .monospacedDigit()
                    .foregroundStyle(tone)
            }
            DeadlineProgressPair(task: task, now: model.now)
                .padding(.vertical, 2)
        }
    }

    private var scheduleText: String {
        var text = task.scheduleText.replacingOccurrences(of: "\n", with: " · ")
        if task.goalDeadline != nil {
            text += " · " + task.goalText
        }
        return text
    }

    private var extraText: String {
        var text = ""
        if let prep = task.preparationDate {
            text += "준비 " + Fmt.md.string(from: prep) + " "
        }
        if let planned = task.plannedDate {
            text += "공부 예정 " + Fmt.md.string(from: planned)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// 예상·남은, 고정, 미룸, 시간 겹침, 마감 위험 lines.
struct SchedTaskInfoLines: View {
    @EnvironmentObject var model: AppModel
    var task: TaskItem

    var body: some View {
        let studyOnly = task.effectiveKind == TaskKinds.study
        let postponed = PostponementLog.total(task)
        VStack(alignment: .leading, spacing: 3) {
            if task.totalEstimatedMinutes > 0 {
                Text("예상 \(WorkloadPlan.duration(task.totalEstimatedMinutes)) · 남은 \(WorkloadPlan.duration(task.remainingEstimatedMinutes))")
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            } else if !studyOnly {
                Text("예상시간 미설정")
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
            if studyOnly && task.scheduleFixed {
                Text("시간 고정").ff(12).foregroundStyle(Theme.muted)
            }
            if !studyOnly {
                Text("공식 일정 고정").ff(12).foregroundStyle(Theme.muted)
            }
            if postponed > 0 {
                Text((task.steps.isEmpty ? "" : "전체 공부 · ") + PostponementLog.badge(postponed))
                    .ff(12, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
            SchedConflictLine(key: task.effectiveKind == TaskKinds.exam ? task.id + ":official" : ScheduleConflicts.key(task.id, nil))
            if !studyOnly {
                SchedRiskLine(taskId: task.id)
            }
        }
    }
}

struct SchedConflictLine: View {
    @EnvironmentObject var model: AppModel
    var key: String

    var body: some View {
        let list = model.scheduleConflicts(for: key)
        if !list.isEmpty {
            Text("시간 겹침 \(list.count)건")
                .ff(12, bold: true)
                .foregroundStyle(Theme.errorInk)
                .help(list.map { $0.description }.joined(separator: "\n"))
        }
    }
}

/// Risk label: 마감 위험 (3) / 마감 촉박 (2) / 마감 임박 (1), coloured by RiskBadge.StateColor.
struct SchedRiskLine: View {
    @EnvironmentObject var model: AppModel
    var taskId: String

    var body: some View {
        if let risk = model.scheduleRiskMap()[taskId] {
            Text(risk.level >= 3 ? "마감 위험" : risk.level == 2 ? "마감 촉박" : "마감 임박")
                .ff(12, bold: true)
                .foregroundStyle(risk.level >= 3 ? Theme.tone(.red) : risk.level == 2 ? Theme.riskAmber : Theme.tone(.green))
                .help(risk.message)
        }
    }
}

/// Divider + 세부계획 세우기 · ▸ n개 펼치기 / ▾ 접기 · step summary + nested plans.
struct SchedTaskPlanSection: View {
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = ScheduleState.shared
    var task: TaskItem
    var plans: [StudyPlanRow]

    init(task: TaskItem, plans: [StudyPlanRow]) {
        self.task = task
        self.plans = plans
    }

    var body: some View {
        let searching = !state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let expanded = state.expanded.contains(task.id) || searching
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
                .padding(.top, 3)
                .padding(.bottom, 4)
            SchedFlowLayout(spacing: 9, lineSpacing: 2) {
                if !task.archived {
                    FocusLink("세부계획 세우기") {
                        dialogs.open(.planHub(taskId: task.id))
                    }
                }
                if !plans.isEmpty {
                    FocusLink(expanded ? "▾ 접기" : "▸ \(plans.count)개 펼치기") {
                        state.toggleExpanded(task.id)
                    }
                }
                if !task.steps.isEmpty {
                    Text(task.stepText)
                        .ff(12, bold: true)
                        .foregroundStyle(Theme.ink(task.displayKind))
                        .padding(.vertical, 3)
                }
            }
            if expanded && !plans.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(plans) { p in
                        StudyPlanCard(plan: p, nested: true)
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}

// MARK: - Study plan card (CreateStudyRow)

struct StudyPlanCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var plan: StudyPlanRow
    var nested: Bool
    var fill: Bool

    init(plan: StudyPlanRow, nested: Bool = false, fill: Bool = false) {
        self.plan = plan
        self.nested = nested
        self.fill = fill
    }

    private var task: TaskItem { plan.task }
    private var ink: Color { Theme.ink(task.effectiveKind) }

    private var canCheck: Bool {
        plan.closedGoal == nil && !task.archived && !task.isCompleted && plan.step != nil
    }

    private var name: String {
        if !nested { return plan.title }
        if let s = plan.step { return s.title }
        if let g = plan.closedGoal, g.stepId != nil { return g.title }
        return "공부 계획"
    }

    var body: some View {
        SchedKindRow(kind: task.effectiveKind, padding: nested ? 7 : 10, fill: fill) {
            header
            SchedPlanCardLines(plan: plan, nested: nested)
            FocusLink("계획 수정") {
                dialogs.open(.progress(taskId: task.id, stepId: plan.step?.id))
            }
            .disabled(!(plan.closedGoal == nil && !task.archived && !task.isCompleted && plan.step != nil))
        }
        .padding(.bottom, nested ? 4 : 0)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 5) {
            SchedCheckBox(checked: plan.checked, enabled: canCheck, help: plan.closedGoal != nil ? "오늘 마감 기록" : "세부 공부 완료") {
                guard let step = plan.step else { return }
                let taskId = task.id
                let stepId = step.id
                let done = !plan.checked
                model.scheduleRun { options in
                    model.setStepCompleted(taskId, stepId, done, options: options)
                }
            }
            .padding(.top, 2)
            Text(name)
                .ff(nested ? 14 : 16, bold: true)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .help(name)
            Spacer(minLength: 8)
            Text("\(plan.percent)%")
                .ff(14, bold: true)
                .foregroundStyle(ink)
        }
        .padding(.bottom, 4)
    }
}

struct SchedPlanCardLines: View {
    @EnvironmentObject var model: AppModel
    var plan: StudyPlanRow
    var nested: Bool

    var body: some View {
        let now = model.now
        let task = plan.task
        let report = plan.closedGoal != nil ? plan.day : StudyTime.displayDay(task, plan.step, plan.day, now)
        VStack(alignment: .leading, spacing: 3) {
            Text(dateText)
                .ff(13)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 0) {
                Text(StudyTime.dday(report, now) + "  ")
                    .ff(12, bold: true)
                    .foregroundStyle(schedDdayColor(report, now))
                Text(timingText)
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
            if !nested {
                Text("\(TaskKinds.display(task.effectiveKind)) 세부 계획 · \(task.subject) · 우선순위 \(TaskPriority.display(task.priority))")
                    .ff(12)
                    .foregroundStyle(Theme.ink(task.effectiveKind))
            }
            if plan.closedGoal == nil, let step = plan.step {
                Text(allocationText(task, step))
                    .ff(12)
                    .foregroundStyle(Theme.muted)
            }
            if plan.step?.scheduleFixed == true {
                Text("시간 고정").ff(12).foregroundStyle(Theme.muted)
            }
            if plan.closedGoal == nil {
                SchedConflictLine(key: ScheduleConflicts.key(task.id, plan.step?.id))
            }
            if plan.postponedCount > 0 {
                Text(PostponementLog.badge(plan.postponedCount))
                    .ff(12, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
        }
    }

    private var dateText: String {
        var text = Fmt.mdWeekday.string(from: plan.day)
        if plan.closedGoal == nil, let step = plan.step, let s = step.plannedStart, let e = step.plannedEnd {
            text += " · " + StudyTime.range(s, e)
        }
        return text
    }

    private var timingText: String {
        if let g = plan.closedGoal {
            if let moved = g.movedTo {
                return "✓ 마감 · \(Fmt.md.string(from: moved))로 이동"
            }
            return "✓ 오늘 계획 마감"
        }
        return "남은 \(WorkloadPlan.duration(plan.minutes))"
    }

    private func allocationText(_ task: TaskItem, _ step: TaskStep) -> String {
        let allocated = StudyTime.slotMinutes(task, step)
        let prefix = allocated > 0 ? "배정 \(WorkloadPlan.duration(allocated)) · " : ""
        return prefix + "예상 \(WorkloadPlan.duration(step.effectiveEstimatedMinutes))"
    }
}

// MARK: - Shared schedule controls

func schedDdayColor(_ day: Date, _ now: Date) -> Color {
    StudyTime.ddayColor(day, now) == "ErrorInk" ? Theme.errorInk : Theme.muted
}

/// Theme key ("UrgencyRed", …) → colour.
func schedTone(_ key: String) -> Color {
    switch key {
    case "UrgencyRed": return Theme.tone(.red)
    case "UrgencyOrange": return Theme.tone(.orange)
    case "UrgencyGreen": return Theme.tone(.green)
    case "UrgencyBlue": return Theme.tone(.blue)
    case "RiskAmber": return Theme.riskAmber
    case "ErrorInk": return Theme.errorInk
    case "Muted": return Theme.muted
    default: return Theme.ink
    }
}

/// Ui.CategoryRow that can stretch to the row height (ScheduleCardPanel).
struct SchedKindRow<Content: View>: View {
    var kind: String
    var padding: CGFloat
    var fill: Bool
    @ViewBuilder var content: Content

    init(kind: String, padding: CGFloat, fill: Bool = false, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.padding = padding
        self.fill = fill
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            content
        }
        .padding(padding)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, maxHeight: fill ? CGFloat.infinity : nil, alignment: .topLeading)
        .background(Theme.section(kind))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.ink(kind)).frame(width: 3).padding(.vertical, 6).allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
    }
}

/// Windows CheckBox: Field fill with HoverLine border; checked = Accent fill with AccentInk tick.
struct SchedCheckBox: View {
    var checked: Bool
    var enabled = true
    var help = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(checked ? Theme.accent : Theme.field)
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(checked ? Theme.accent : Theme.hoverLine, lineWidth: 1)
                )
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accentInk)
                        .opacity(checked ? 1 : 0)
                )
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .help(help)
    }
}

/// Labelled check box (CheckBox with Content).
struct SchedCheckToggle: View {
    var label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            SchedCheckBox(checked: isOn) {
                isOn.toggle()
            }
            Text(label)
                .ff(14)
                .foregroundStyle(Theme.ink)
                .onTapGesture {
                    isOn.toggle()
                }
        }
        .padding(.vertical, 6)
    }
}

/// ComboBox replacement: a large button that opens a list of choices.
struct ScheduleChoiceMenu: View {
    var options: [String]
    @Binding var selection: String
    var width: CGFloat? = nil
    /// Field look (dialog forms) instead of a toolbar button.
    var field = false
    var tint: ((String) -> Color)? = nil
    @State private var open = false

    var body: some View {
        Group {
            if field {
                Button {
                    open = true
                } label: {
                    label
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    open = true
                } label: {
                    label
                        .frame(width: width.map { max(40, $0 - 28) }, alignment: .leading)
                }
                .focusButton(size: 14)
            }
        }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection = option
                        open = false
                    } label: {
                        Text(option)
                            .ff(15, bold: option == selection)
                            .foregroundStyle(tint?(option) ?? Theme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(option == selection ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .frame(minWidth: max(width ?? 160, 160))
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            Text(selection)
                .ff(15)
                .foregroundStyle(tint?(selection) ?? Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted)
        }
    }
}

/// WrapPanel: lays children left to right and wraps to new lines.
struct SchedFlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
            }
            x += size.width
            widest = max(widest, x)
            x += spacing
            rowHeight = max(rowHeight, size.height)
        }
        let width = min(widest, proposal.width ?? widest)
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
            }
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Message box (MessageBox.Show) for the schedule dialogs: info, Yes/No or Yes/No/Cancel.
struct SchedAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    /// false = info box with one 확인 button.
    var question = false
    var cancel = false
    var onYes: () -> Void = {}
    var onNo: () -> Void = {}
    var onCancel: () -> Void = {}

    static func info(_ message: String, title: String = "FOCUS") -> SchedAlert {
        SchedAlert(title: title, message: message)
    }
}

extension View {
    func schedAlert(_ item: Binding<SchedAlert?>) -> some View {
        let shown = Binding<Bool>(get: {
            item.wrappedValue != nil
        }, set: { value in
            if !value { item.wrappedValue = nil }
        })
        return alert(item.wrappedValue?.title ?? "", isPresented: shown, presenting: item.wrappedValue) { a in
            if !a.question {
                Button("확인") {
                    DispatchQueue.main.async { a.onYes() }
                }
            } else if a.cancel {
                Button("예") {
                    DispatchQueue.main.async { a.onYes() }
                }
                Button("아니요") {
                    DispatchQueue.main.async { a.onNo() }
                }
                Button("취소", role: .cancel) {
                    DispatchQueue.main.async { a.onCancel() }
                }
            } else {
                Button("예") {
                    DispatchQueue.main.async { a.onYes() }
                }
                Button("아니요", role: .cancel) {
                    DispatchQueue.main.async { a.onNo() }
                }
            }
        } message: { a in
            Text(a.message)
        }
    }
}

import SwiftUI
import AppKit
import FocusCore

// Agent D: planning dialogs (inv-widget §3.13–3.18a) and helpers shared by the
// timetable, calendar, study and analytics files.

// MARK: - Theme key → colour

/// Maps Windows theme keys returned by FocusCore ("ExamInk", "UrgencyRed", …) to colours.
enum PlanningInk {
    static func color(_ key: String) -> Color {
        switch key {
        case "ExamInk": return Theme.ink(TaskKinds.exam)
        case "AssignmentInk": return Theme.ink(TaskKinds.assignment)
        case "ProjectInk": return Theme.ink(TaskKinds.project)
        case "StudyInk": return Theme.ink(TaskKinds.study)
        case "Muted": return Theme.muted
        case "UrgencyRed": return Theme.tone(.red)
        case "UrgencyOrange": return Theme.tone(.orange)
        case "UrgencyGreen": return Theme.tone(.green)
        case "UrgencyBlue": return Theme.tone(.blue)
        case "RiskAmber": return Theme.riskAmber
        case "ErrorInk": return Theme.errorInk
        case "SuccessInk": return Theme.successInk
        case "AdvisoryInk": return Theme.advisoryInk
        case "PriorityCritical": return Theme.priority(TaskPriority.critical)
        case "PriorityHigh": return Theme.priority("높음")
        default: return Theme.ink
        }
    }
}

/// Windows Timetable{Kind}Surface / Ink / Border / DoneSurface ("불가" and 생활 use Blocked).
enum TimetablePalette {
    static func isBlocked(_ kind: String) -> Bool {
        kind == "불가" || kind == TaskKinds.life
    }

    static func surface(_ kind: String, done: Bool) -> Color {
        if isBlocked(kind) { return Theme.blockedFill }
        return Theme.blockFill(kind, done: done)
    }

    static func ink(_ kind: String) -> Color {
        if isBlocked(kind) { return Theme.blockedInk }
        return Theme.blockInk(kind)
    }

    static func border(_ kind: String) -> Color {
        if isBlocked(kind) { return Theme.blockedBorder }
        return Theme.kind(kind)
    }
}

// MARK: - Remembered page state (Windows keeps it for the manager window lifetime)

@MainActor
final class PlanningUIState: ObservableObject {
    static let shared = PlanningUIState()

    @Published var timetableWeek: Date?
    @Published var timetableFilter = "전체"
    @Published var timetableIncludeDone = true
    @Published var calendarSelected = Date().startOfDay
    @Published var calendarIncludeDone = true
    @Published var studyKind = TaskKinds.study
    @Published var analyticsDays = 7
    @Published var analyticsSubject: String?
}

// MARK: - Move picker result (shared with Agent C's ProgressDialog)

/// Result channel of 일정 이동 · 시간 선택 (§3.18).
///
/// Protocol for the caller (ProgressDialog, "시간표에서 이동"):
/// 1. `MovePickerResult.shared.request(taskId:stepId:minutes:returnTo:draft:)` with the minutes still
///    needed (RemainingFor(estimate, typed percent)), the dialog to reopen and, optionally, the unsaved draft.
/// 2. `dialogs.open(.movePicker(taskId:stepId:))`.
/// 3. The picker reopens `returnTo` (default `.progress(taskId:stepId:)`) after "이 시간 선택" or "취소".
///    On appear, the caller reads `MovePickerResult.shared.take(taskId:)` (nil = cancelled) and
///    `MovePickerResult.shared.takeDraft()` to restore its fields.
@MainActor
final class MovePickerResult: ObservableObject {
    struct Choice: Equatable {
        var taskId: String
        var stepId: String?
        var start: Date
        var minutes: Int
        /// "{ScheduleRestMinutes}분 쉬는시간" checkbox.
        var rest: Bool

        var end: Date { start.addingMinutes(minutes) }
    }

    static let shared = MovePickerResult()

    @Published var choice: Choice?
    /// Minutes requested by the caller, by ScheduleConflicts.key(taskId, stepId).
    var requestedMinutes: [String: Int] = [:]
    /// Dialog reopened after the picker closes.
    var returnTo: FocusDialog?
    /// Opaque storage for the caller's unsaved draft.
    var callerDraft: Any?

    func request(taskId: String, stepId: String?, minutes: Int, returnTo: FocusDialog? = nil, draft: Any? = nil) {
        requestedMinutes[ScheduleConflicts.key(taskId, stepId)] = minutes
        self.returnTo = returnTo
        callerDraft = draft
        choice = nil
    }

    /// Returns and clears the choice for the task (any step).
    func take(taskId: String) -> Choice? {
        guard let c = choice, c.taskId == taskId else { return nil }
        choice = nil
        return c
    }

    /// Returns and clears the choice for one task/step.
    func take(taskId: String, stepId: String?) -> Choice? {
        guard let c = choice, c.taskId == taskId, c.stepId == stepId else { return nil }
        choice = nil
        return c
    }

    func takeDraft() -> Any? {
        let d = callerDraft
        callerDraft = nil
        return d
    }
}

// MARK: - Small controls

/// Windows ComboBox (height 39, Field background) with a big popover list.
struct PlanningChoice: View {
    var options: [String]
    @Binding var selection: String
    var width: CGFloat? = nil
    @State private var open = false

    init(options: [String], selection: Binding<String>, width: CGFloat? = nil) {
        self.options = options
        self._selection = selection
        self.width = width
    }

    var body: some View {
        Button {
            open = true
        } label: {
            HStack(spacing: 6) {
                Text(selection)
                    .ff(15)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: 39)
            .macField(focused: open)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            if options.count > 12 {
                ScrollView {
                    optionList
                }
                .frame(width: max(160, width ?? 180), height: 380)
            } else {
                optionList
                    .frame(width: max(160, width ?? 180))
            }
        }
    }

    private var optionList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                    open = false
                } label: {
                    Text(option)
                        .ff(15)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(option == selection ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
    }
}

/// Windows CheckBox (Accent fill when checked) at a readable size.
struct PlanningCheck: View {
    var title: String
    @Binding var isOn: Bool
    var size: CGFloat = 14

    init(_ title: String, isOn: Binding<Bool>, size: CGFloat = 14) {
        self.title = title
        self._isOn = isOn
        self.size = size
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).ff(size).foregroundStyle(Theme.ink)
        }
        .toggleStyle(.checkbox)
    }
}

/// Full-width dialog button (ExtraWindows.Button inside a vertical StackPanel).
struct PlanningWideButton: View {
    var title: String
    var primary = false
    var action: () -> Void

    init(_ title: String, primary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.primary = primary
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .focusButton(primary ? .primary : .normal)
    }
}

/// Wrap panel (WPF WrapPanel).
struct PlanningFlow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            widest = max(widest, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        let width = proposal.width ?? widest
        return CGSize(width: width.isFinite ? width : widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > bounds.width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((index: i, size: size))
            x += size.width + spacing
        }
        var y = bounds.minY
        for row in rows {
            let height = row.map { $0.size.height }.max() ?? 0
            var cx = bounds.minX
            for item in row {
                let top = y + (height - item.size.height) / 2
                subviews[item.index].place(at: CGPoint(x: cx, y: top), anchor: .topLeading, proposal: ProposedViewSize(item.size))
                cx += item.size.width + spacing
            }
            y += height + lineSpacing
        }
    }
}

/// Kind row with an explicit background and left border (CategoryRow variant for done cards).
struct PlanningKindRow<Content: View>: View {
    var fill: Color
    var edge: Color
    var padding: CGFloat = 10
    var outline: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            content
        }
        .padding(padding)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(alignment: .leading) {
            Rectangle().fill(edge).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay {
            if let outline {
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(outline, lineWidth: 2)
            }
        }
    }
}

/// Case-insensitive distinct, keeping the first spelling.
func planningDistinct(_ names: [String]) -> [String] {
    var result: [String] = []
    for name in names {
        if !result.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            result.append(name)
        }
    }
    return result
}

// MARK: - Before/after comparison (§3.18a MoveComparison)

struct PlanCompareView: View {
    var before: [TaskItem]
    var after: [TaskItem]
    var blocks: [UnavailableBlock]
    var days: [Date]
    var moved: Set<String>
    @State private var page = 0

    init(before: [TaskItem], after: [TaskItem], blocks: [UnavailableBlock], days: [Date], moved: Set<String>) {
        self.before = before
        self.after = after
        self.blocks = blocks
        self.days = days
        self.moved = moved
    }

    private var affected: [Date] {
        let unique = Set(days.map { $0.startOfDay })
        return unique.sorted()
    }

    var body: some View {
        let list = affected
        let pages = max(1, (list.count + 1) / 2)
        let current = min(page, pages - 1)
        let slice = Array(list.dropFirst(current * 2).prefix(2))
        VStack(alignment: .leading, spacing: 4) {
            ForEach(slice, id: \.self) { day in
                dayPanel(day)
            }
            Pager(page: $page, pages: pages, count: list.count)
        }
    }

    private func dayPanel(_ day: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Fmt.mdWeekday.string(from: day)).ff(15, bold: true).foregroundStyle(Theme.ink)
            HStack(alignment: .top, spacing: 8) {
                PlanCompareColumn(tasks: before, blocks: blocks, day: day, heading: "변경 전", moved: moved)
                PlanCompareColumn(tasks: after, blocks: blocks, day: day, heading: "변경 후", moved: moved)
            }
            .padding(.bottom, 6)
        }
    }
}

private struct PlanCompareRow: Identifiable {
    var id: String
    var start: Date
    var end: Date
    var title: String
    var kind: String
    var key: String
}

struct PlanCompareColumn: View {
    var tasks: [TaskItem]
    var blocks: [UnavailableBlock]
    var day: Date
    var heading: String
    var moved: Set<String>

    private var rows: [PlanCompareRow] {
        let a = day.startOfDay
        let z = a.addingDays(1)
        var result: [PlanCompareRow] = []
        for s in ScheduleConflicts.slots(tasks, includeCompleted: true, calendarHistory: true) where s.start < z && s.end > a {
            result.append(PlanCompareRow(id: s.key, start: s.start, end: s.end, title: s.title, kind: s.kind, key: s.key))
        }
        for (i, b) in AvailabilityOccurrences.between(blocks, a, z).enumerated() {
            result.append(PlanCompareRow(id: "block-\(i)", start: b.start, end: b.end, title: b.title, kind: "불가", key: ""))
        }
        return result.sorted { x, y in
            if x.start != y.start { return x.start < y.start }
            return x.end < y.end
        }
    }

    private var untimed: [String] {
        let a = day.startOfDay
        var seen = Set<String>()
        var result: [String] = []
        for e in ScheduleCalendarData.entries(ScheduleArchive.calendarTasks(tasks)) where e.day == a {
            let timed = StudyTime.times(e.task, e.step).0 != nil
            if e.isPlan && timed { continue }
            let key = e.task.id + "|" + (e.step?.id ?? "-") + "|\(e.order)"
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(e.title + " · " + (e.isPlan ? "시간 미정" : e.label))
        }
        return result
    }

    private func text(_ r: PlanCompareRow) -> String {
        let a = day.startOfDay
        let z = a.addingDays(1)
        let from = Fmt.time.string(from: r.start < a ? a : r.start)
        let to = r.end >= z ? "24:00" : Fmt.time.string(from: r.end)
        return "\(from)–\(to)  \(r.title)"
    }

    var body: some View {
        let list = rows
        VStack(alignment: .leading, spacing: 2) {
            Text(heading).ff(14, bold: true).foregroundStyle(Theme.ink)
            if list.isEmpty {
                Text("· 배정된 시간 없음").ff(12).foregroundStyle(Theme.muted)
            }
            ForEach(list) { r in
                row(r)
            }
            ForEach(untimed, id: \.self) { line in
                Text(line).ff(11).foregroundStyle(Theme.muted)
            }
            Text("남은 공부 " + WorkloadPlan.duration(WorkloadPlan.calendarMinutesOn(tasks, day)))
                .ff(12, bold: true)
                .foregroundStyle(Theme.ink(TaskKinds.study))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    @ViewBuilder
    private func row(_ r: PlanCompareRow) -> some View {
        let isMoved = !r.key.isEmpty && moved.contains(r.key)
        let label = Text(text(r)).ff(12, bold: isMoved).foregroundStyle(Theme.ink)
        if r.kind == "불가" {
            label
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        } else {
            PlanningKindRow(fill: Theme.section(r.kind), edge: Theme.ink(r.kind), padding: 4, outline: isMoved ? Theme.accent : nil) {
                label
            }
        }
    }
}

// MARK: - 세부계획 세우기 (§3.13, 440 wide)

struct PlanHubDialog: View {
    let taskId: String
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        DialogFrame("세부계획 세우기", width: 440) {
            if let task = model.task(taskId) {
                content(task)
            } else {
                Text("일정을 찾을 수 없어요.").ff(14).foregroundStyle(Theme.muted)
            }
        }
        .onAppear {
            if let t = model.task(taskId), t.effectiveKind == TaskKinds.study {
                dialogs.open(.details(request: EditRequest(task: t, isNew: false), focusPlans: false))
            }
        }
    }

    @ViewBuilder
    private func content(_ task: TaskItem) -> some View {
        let eligible = model.canGenerateAutoPlan(taskId)
        Text(task.title).ff(20, bold: true).foregroundStyle(Theme.ink)
        Text("\(Fmt.monthDayTime.string(from: WorkloadPlan.cutoff(task))) · \(task.overallProgress)% 완료")
            .ff(14)
            .foregroundStyle(Theme.muted)
        if !task.steps.isEmpty {
            let done = task.steps.filter { $0.done || $0.effectiveProgress == 100 }.count
            Text("\(task.steps.count)개 계획 · \(done)개 완료").ff(14).foregroundStyle(Theme.ink)
        }
        PlanningWideButton("직접 계획 추가 / 수정") {
            dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: true))
        }
        .padding(.top, 8)
        PlanningWideButton("AUTO 계획표", primary: true) {
            dialogs.open(.autoPlan(taskId: taskId))
        }
        .disabled(!eligible)
        if !eligible {
            Text("진행·배정된 계획은 직접 수정하거나 일정 재배치를 이용하세요.")
                .ff(12)
                .foregroundStyle(Theme.muted)
                .padding(.top, 5)
        }
    }
}

// MARK: - AUTO 계획표 (§3.14, 580×690)

private struct AutoPlanInputs: Equatable {
    var scope: String
    var total: String
    var dayBefore: Bool
    var rest: Bool
}

struct AutoPlanDialog: View {
    let taskId: String
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var loaded = false
    @State private var allowed = true
    @State private var existing = false
    @State private var scope = ""
    @State private var total = ""
    @State private var dayBefore = true
    @State private var rest = true
    @State private var status = ""
    @State private var missing: [String] = []
    @State private var result: AcademicAssistant.ReverseResult? = nil
    @State private var parts: [AcademicAssistant.Part] = []
    @State private var signature = ""
    @State private var previewInputs: AutoPlanInputs? = nil

    init(taskId: String) {
        self.taskId = taskId
    }

    private var inputs: AutoPlanInputs {
        AutoPlanInputs(scope: scope, total: total, dayBefore: dayBefore, rest: rest)
    }

    private var stale: Bool {
        previewInputs != nil && previewInputs != inputs
    }

    var body: some View {
        DialogFrame("AUTO 계획표", width: 580) {
            if !allowed {
                Text("아직 시작하지 않았고 시각을 배정하지 않은 세부 계획만 자동 생성할 수 있어요. 기존 공부 계획은 세부계획 또는 재계획에서 수정하세요.")
                    .ff(14)
                    .fixedSize(horizontal: false, vertical: true)
                PlanningWideButton("닫기") { dialogs.close() }
            } else if let task = model.task(taskId) {
                form(task)
                previewArea(task)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if loaded { return }
        loaded = true
        allowed = model.canGenerateAutoPlan(taskId)
        let d = model.autoPlanDefaults(taskId)
        scope = d.scope
        total = String(d.total)
        existing = d.existing
    }

    @ViewBuilder
    private func form(_ task: TaskItem) -> some View {
        Text(task.title).ff(20, bold: true).foregroundStyle(Theme.ink(task.effectiveKind))
        Text("공식 기한 \(Fmt.monthDayTime.string(from: WorkloadPlan.cutoff(task))) · 변경하지 않음")
            .ff(13)
            .foregroundStyle(Theme.muted)
        FormField(existing ? "기존 미배정 계획 (예상시간 유지)" : "공부 범위 · 한 줄에 한 단계") {
            scopeEditor
        }
        .padding(.top, 9)
        FormField("총 예상시간 (분)") {
            FocusTextField(placeholder: "180", text: $total)
                .disabled(existing)
        }
        PlanningCheck("마감 전날까지 끝내기", isOn: $dayBefore)
            .padding(.top, 9)
        PlanningCheck("공부 사이 10분 여유", isOn: $rest)
        if stale {
            StatusText(text: "변경된 입력으로 다시 미리보기를 눌러 주세요.")
        } else {
            StatusText(text: status)
        }
        PlanningWideButton("자동 배치 미리보기", primary: true, action: render)
    }

    @ViewBuilder
    private var scopeEditor: some View {
        if existing {
            Text(scope)
                .ff(15)
                .foregroundStyle(Theme.muted)
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 85, alignment: .topLeading)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        } else {
            TextEditor(text: $scope)
                .font(FocusFont.font(15))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 85, maxHeight: 160)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func previewArea(_ task: TaskItem) -> some View {
        if !stale {
            ForEach(missing, id: \.self) { name in
                Text(name + " · 배치 불가").ff(12).foregroundStyle(Theme.errorInk)
            }
            if let r = result {
                let draft = draftTask(task, r)
                let after = model.tasks.map { $0.id == task.id ? draft : $0 }
                let moved = Set(draft.steps.map { ScheduleConflicts.key(task.id, $0.id) })
                PlanCompareView(before: model.tasks, after: after, blocks: model.prefs.effectiveBlocks,
                                days: r.slots.map { $0.start.startOfDay }, moved: moved)
                PlanningWideButton("이 계획으로 저장", primary: true, action: save)
            }
        }
    }

    private func draftTask(_ task: TaskItem, _ r: AcademicAssistant.ReverseResult) -> TaskItem {
        var draft = task
        draft.steps = model.reverseSteps(taskId, r)
        return draft
    }

    private func render() {
        result = nil
        missing = []
        status = ""
        previewInputs = inputs
        guard model.canGenerateAutoPlan(taskId), let task = model.task(taskId) else {
            status = "원본 일정이 변경되었습니다."
            return
        }
        let split = model.autoPlanParts(taskId, scope: scope, total: total)
        guard let list = split.parts else {
            status = split.error
            return
        }
        guard let r = model.reversePreview(taskId, parts: list, dayBefore: dayBefore, rest: rest) else {
            status = "원본 일정이 변경되었습니다."
            return
        }
        if !r.missing.isEmpty {
            status = "마감 전 모든 단계를 넣을 수 없습니다. 시간·단계를 조정하거나 전날 완료 옵션을 변경하세요."
            missing = r.missing
            return
        }
        parts = list
        signature = ScheduleBatch.signature(task)
        result = r
    }

    private func save() {
        guard let r = result else { return }
        let outcome = model.applyReversePlan(taskId, parts: parts, dayBefore: dayBefore, rest: rest, previewed: r, signature: signature)
        if outcome.succeeded {
            if !outcome.message.isEmpty { model.notify(outcome.message) }
            dialogs.close()
        } else {
            status = outcome.message
        }
    }
}

// MARK: - 갑작스러운 일정 · 재계획 (§3.15, 590×700)

private struct ReplanInputs: Equatable {
    var title: String
    var day: Date
    var start: Int?
    var end: Int?
    var rest: Bool
}

struct ReplanDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var title = "개인 일정"
    @State private var day = Date().startOfDay
    @State private var start: Int? = 18 * 60
    @State private var end: Int? = 20 * 60
    @State private var rest = true
    @State private var status = ""
    @State private var preview: ReplanPreview? = nil
    @State private var previewInputs: ReplanInputs? = nil

    private var inputs: ReplanInputs {
        ReplanInputs(title: title, day: day, start: start, end: end, rest: rest)
    }

    private var stale: Bool {
        previewInputs != nil && previewInputs != inputs
    }

    var body: some View {
        DialogFrame("갑작스러운 일정 · 재계획", width: 590) {
            if !model.canPlanChanges {
                Text("데이터 복구 또는 결산 복구를 먼저 완료하세요.").ff(14)
            } else {
                form
                if !stale, let p = preview {
                    previewView(p)
                }
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        FormField("공부할 수 없는 이유") {
            FocusTextField(placeholder: "개인 일정", text: $title)
        }
        FormField("날짜 (30일 이내)") {
            DateInput(date: requiredDate($day))
        }
        FormField("시작 (시:분)") {
            TimeInput(minutes: $start)
        }
        FormField("종료 (시:분, 다음 날 가능)") {
            TimeInput(minutes: $end)
        }
        PlanningCheck("이동된 공부 사이 10분 쉬는 시간", isOn: $rest)
        StatusText(text: stale ? "변경된 입력으로 다시 계산해 주세요." : status)
        PlanningWideButton("변경안 계산", primary: true, action: calculate)
    }

    @ViewBuilder
    private func previewView(_ p: ReplanPreview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(p.header).ff(15, bold: true).foregroundStyle(Theme.ink)
            let moves = p.moveLines
            ForEach(0..<moves.count, id: \.self) { i in
                Text(moves[i].title).ff(14, bold: true).foregroundStyle(Theme.ink)
                Text(moves[i].change).ff(13).foregroundStyle(Theme.successInk)
            }
            ForEach(p.unresolvedLines, id: \.self) { line in
                Text(line).ff(13).foregroundStyle(Theme.errorInk)
            }
            if let empty = p.emptyLine {
                Text(empty).ff(13).foregroundStyle(Theme.muted)
            }
            Text(ReplanPreview.note)
                .ff(12)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            PlanningWideButton("변경 적용", primary: true) { apply(p) }
        }
        .padding(.top, 6)
    }

    private func calculate() {
        preview = nil
        status = ""
        previewInputs = inputs
        let r = model.replanPreview(title: title, day: day, start: ClockText.text(start), end: ClockText.text(end), rest: rest)
        if let p = r.preview {
            preview = p
        } else {
            status = r.message
        }
    }

    private func apply(_ p: ReplanPreview) {
        model.run({ options in
            model.applyReplan(p, options: options)
        }, onFinish: { result in
            if result.succeeded || result.message.hasPrefix("공부 불가 시간은 저장했지만") {
                dialogs.close()
            } else if case .failed(let message) = result, !message.isEmpty {
                status = message
            }
        })
    }
}

// MARK: - 공부 불가 시간 설정 (§3.16, 500×720)

struct UnavailableDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    private static let modes = ["매일 반복", "매주 선택 요일", "특정 날짜"]
    /// Monday-first .NET weekdays (0 = Sunday).
    private static let dayOrder = [1, 2, 3, 4, 5, 6, 0]

    @State private var loaded = false
    @State private var blocks: [UnavailableBlock] = []
    @State private var title = ""
    @State private var mode = "매주 선택 요일"
    @State private var days: Set<Int> = [Date().dotNetWeekday]
    @State private var date = Date().startOfDay
    @State private var start: Int? = 9 * 60
    @State private var end: Int? = 12 * 60
    @State private var allDay = false
    @State private var collapse = "자동"
    @State private var editing: Int? = nil
    @State private var status = ""

    var body: some View {
        DialogFrame("공부 불가 시간 설정", width: 500) {
            Text("수업·알바·취침 등 공부할 수 없는 시간대를 등록하세요. 겹치는 시간은 한 번만 제외됩니다.")
                .ff(13)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            draftForm
            Text("등록한 공부 불가 시간").ff(16, bold: true).foregroundStyle(Theme.ink).padding(.top, 12)
            blockList
            PlanningWideButton("저장", primary: true, action: save)
            PlanningWideButton("취소") { dialogs.close() }
        }
        .onAppear {
            if !loaded {
                loaded = true
                blocks = model.prefs.unavailableBlocks
            }
        }
    }

    @ViewBuilder
    private var draftForm: some View {
        FormField("일정 이름") {
            FocusTextField(placeholder: "예: 수업, 알바, 취침", text: $title)
        }
        FormField("적용 방식") {
            PlanningChoice(options: UnavailableDialog.modes, selection: $mode)
        }
        if mode == "매주 선택 요일" {
            HStack(spacing: 10) {
                ForEach(UnavailableDialog.dayOrder, id: \.self) { d in
                    PlanningCheck(StudyAvailability.dayLabel(d), isOn: dayBinding(d), size: 15)
                }
            }
            .padding(.vertical, 5)
        }
        if mode == "특정 날짜" {
            FormField("날짜") {
                DateInput(date: requiredDate($date))
            }
        }
        HStack(alignment: .top, spacing: 10) {
            FormField("시작 시간 (시:분)") {
                TimeInput(minutes: $start)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FormField("종료 시간") {
                TimeInput(minutes: $end, allow24: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(allDay)
        .opacity(allDay ? 0.5 : 1)
        FormField("시간표에서 접기") { PlanningChoice(options: ["자동", "접기", "펼치기"], selection: $collapse) }
        PlanningCheck("하루 종일 공부 불가", isOn: $allDay)
            .padding(.top, 8)
        Text("취침처럼 종료 시간이 시작보다 이르면 다음 날까지 적용돼요. 종료 시각 24:00도 입력할 수 있어요.")
            .ff(12)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        PlanningWideButton(editing == nil ? "+ 시간대 추가" : "시간대 변경") {
            _ = commitDraft()
        }
        StatusText(text: status)
    }

    private func dayBinding(_ d: Int) -> Binding<Bool> {
        Binding(get: { days.contains(d) }, set: { on in
            if on {
                days.insert(d)
            } else {
                days.remove(d)
            }
        })
    }

    @ViewBuilder
    private var blockList: some View {
        if blocks.isEmpty {
            Text("등록된 공부 불가 시간이 없어요.").ff(13).foregroundStyle(Theme.muted)
        }
        ForEach(0..<blocks.count, id: \.self) { i in
            blockCard(i, blocks[i])
        }
    }

    private func blockCard(_ index: Int, _ block: UnavailableBlock) -> some View {
        let map = block.bedtimeOverrides
        let keys = Array(map.keys.sorted(by: >).prefix(8))
        return VStack(alignment: .leading, spacing: 3) {
            Text(block.title).ff(14, bold: true).foregroundStyle(Theme.ink)
            Text(StudyAvailability.describe(block).replacingOccurrences(of: " | ", with: "  |  "))
                .ff(12)
                .foregroundStyle(Theme.muted)
            ForEach(keys, id: \.self) { key in
                HStack(spacing: 8) {
                    let shifted = map[key] ?? Date()
                    Text("\(key) 회차 · 취침 \(Fmt.monthDayTime.string(from: shifted))").ff(12).foregroundStyle(Theme.advisoryInk)
                    Button("예외 취소") { cancelOverride(index, key) }
                        .focusButton(size: 13, compact: true)
                }
            }
            HStack(spacing: 6) {
                Button("수정") { edit(index) }
                    .focusButton(compact: true)
                Button("삭제") { remove(index) }
                    .focusButton(.danger, compact: true)
            }
            .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.top, 5)
    }

    private func cancelOverride(_ index: Int, _ key: String) {
        guard blocks.indices.contains(index) else { return }
        var map = blocks[index].bedtimeOverrides
        map[key] = nil
        blocks[index].bedtimeOverrides = map
    }

    private func edit(_ index: Int) {
        guard blocks.indices.contains(index) else { return }
        let block = blocks[index]
        editing = index
        collapse = block.collapseInTimetable.map { $0 ? "접기" : "펼치기" } ?? "자동"
        title = block.title
        if block.date != nil {
            mode = "특정 날짜"
        } else if Set(block.days).count == 7 {
            mode = "매일 반복"
        } else {
            mode = "매주 선택 요일"
        }
        date = (block.date ?? Date()).startOfDay
        days = Set(block.days)
        start = block.startMinute
        end = block.endMinute
        allDay = block.startMinute == 0 && block.endMinute == 1440
        status = "내용을 변경한 뒤 시간대 변경을 눌러주세요."
    }

    private func remove(_ index: Int) {
        guard blocks.indices.contains(index) else { return }
        blocks.remove(at: index)
        if let e = editing {
            if e == index {
                resetDraft()
            } else if e > index {
                editing = e - 1
            }
        }
    }

    private func resetDraft() {
        editing = nil
        title = ""
        collapse = "자동"
        allDay = false
        start = 9 * 60
        end = 12 * 60
    }

    private func commitDraft() -> Bool {
        let ordered = UnavailableDialog.dayOrder.filter { days.contains($0) }
        let made = AppModel.makeUnavailableBlock(title: title, mode: mode, days: ordered, date: date,
                                                 start: ClockText.text(start), end: ClockText.text(end), allDay: allDay)
        guard var block = made.block else {
            status = made.error
            return false
        }
        block.collapseInTimetable = collapse == "자동" ? nil : collapse == "접기"
        if let e = editing, blocks.indices.contains(e) {
            let old = blocks[e]
            let sameDays = old.days.sorted() == block.days.sorted()
            if old.date == block.date && old.startMinute == block.startMinute && old.endMinute == block.endMinute && sameDays {
                block.bedtimeOverrides = old.bedtimeOverrides
                block.wakeOverrides = old.wakeOverrides
            }
            blocks[e] = block
        } else {
            blocks.append(block)
        }
        resetDraft()
        status = ""
        return true
    }

    private func save() {
        let pending = editing != nil || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if pending && !commitDraft() { return }
        let list = blocks
        model.run({ options in
            model.saveUnavailableBlocks(list, options: options)
        }, onFinish: { result in
            if result.succeeded {
                dialogs.close()
            } else {
                status = result.message
            }
        })
    }
}

// MARK: - 일정 이동 · 시간 선택 (§3.18, 850×780)

struct MovePickerDialog: View {
    let taskId: String
    let stepId: String?
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var rest = true
    @State private var week = TimetableGeometry.monday(Date())
    @State private var date = Date().startOfDay
    @State private var clock: Int? = 9 * 60
    @State private var chosen: Date? = nil
    @State private var status = ""
    @State private var statusOK = false
    @State private var askWeek: Date? = nil

    init(taskId: String, stepId: String?) {
        self.taskId = taskId
        self.stepId = stepId
    }

    private var source: RecoveryPlanner.Source? {
        model.moveSource(taskId: taskId, stepId: stepId)
    }

    private var minutes: Int {
        let key = ScheduleConflicts.key(taskId, stepId)
        if let m = MovePickerResult.shared.requestedMinutes[key] { return m }
        return source?.remaining ?? 0
    }

    private var returnDialog: FocusDialog {
        MovePickerResult.shared.returnTo ?? .progress(taskId: taskId, stepId: stepId)
    }

    var body: some View {
        DialogFrame("일정 이동 · 시간 선택", width: 850) {
            if let s = source, minutes > 0 {
                picker(s)
            } else {
                Text("완료·고정·집중 중이거나 시간이 미정인 항목은 직접 상세 계획에서 확인하세요.").ff(14)
                PlanningWideButton("닫기") { finish(nil) }
            }
        }
        .alert("일정 선택", isPresented: Binding(get: { askWeek != nil }, set: { if !$0 { askWeek = nil } }), presenting: askWeek) { target in
            Button("예") { setWeek(target) }
            Button("아니요", role: .cancel) {}
        } message: { _ in
            Text("다음 주 이후의 시간을 확인할까요?")
        }
    }

    @ViewBuilder
    private func picker(_ s: RecoveryPlanner.Source) -> some View {
        let now = Date()
        let reservations = ScheduleConflicts.slots(model.tasks, includeCompleted: true, calendarHistory: true).filter { !$0.completed || $0.end > now }
        let occurrences = AvailabilityOccurrences.between(model.prefs.effectiveBlocks, week, week.addingDays(7))
        Text(s.title + " · " + WorkloadPlan.duration(minutes)).ff(18, bold: true).foregroundStyle(Theme.ink)
        PlanningCheck("\(model.prefs.scheduleRestMinutes)분 쉬는시간", isOn: $rest)
            .padding(.vertical, 6)
        PlanningFlow(spacing: 6) {
            DateInput(date: requiredDate($date))
            TimeInput(minutes: $clock)
            Button("‹ 이전 주") { changeWeek(week.addingDays(-7)) }
                .focusButton()
            Button("이번 주") { changeWeek(Date()) }
                .focusButton()
            Button("다음 주 ›") { changeWeek(week.addingDays(7)) }
                .focusButton()
            Button("직접 입력 확인") { direct(s, reservations) }
                .focusButton()
        }
        Text("\(Fmt.md.string(from: week))–\(Fmt.md.string(from: week.addingDays(6))) · 초록 빈 시간 · 회색 선택 불가 · ⭐ 추천")
            .ff(14, bold: true)
            .foregroundStyle(Theme.ink)
            .padding(.top, 4)
        grid(s, reservations, occurrences)
        if !status.isEmpty {
            Text(status).ff(13, bold: true).foregroundStyle(statusOK ? Theme.ink(TaskKinds.study) : Theme.errorInk)
        }
        if let at = chosen, check(s, at, reservations).available {
            comparison(s, at)
        }
        PlanningWideButton("이 시간 선택", primary: true) { select(s, reservations) }
        PlanningWideButton("취소") { finish(nil) }
    }

    private func check(_ s: RecoveryPlanner.Source, _ at: Date, _ reservations: [CalendarSlot]) -> MovePlanner.Check {
        let unavailable = AvailabilityOccurrences.between(model.prefs.effectiveBlocks, at.startOfDay.addingDays(-1), at.startOfDay.addingDays(2))
        return MovePlanner.available(s, at, minutes, now: Date(), reservations: reservations, unavailable: unavailable, rest: rest,
                                     liveEnd: model.focusReservedUntil, liveTaskId: model.focusLockedTaskId, restMinutes: model.prefs.scheduleRestMinutes)
    }

    private func cellCheck(_ s: RecoveryPlanner.Source, _ at: Date, _ reservations: [CalendarSlot], _ occurrences: [AvailabilityOccurrences.Occurrence]) -> MovePlanner.Check {
        MovePlanner.available(s, at, minutes, now: Date(), reservations: reservations, unavailable: occurrences, rest: rest,
                              liveEnd: model.focusReservedUntil, liveTaskId: model.focusLockedTaskId, restMinutes: model.prefs.scheduleRestMinutes)
    }

    private func grid(_ s: RecoveryPlanner.Source, _ reservations: [CalendarSlot], _ occurrences: [AvailabilityOccurrences.Occurrence]) -> some View {
        let days = (0..<7).map { week.addingDays($0) }
        let seats = days.map { day in
            SeatOptions.build(day: day, minutes: minutes) { at in
                cellCheck(s, at, reservations, occurrences).available
            }
        }
        let recommended = SeatOptions.recommend(seats.flatMap { $0 })
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 28)
                    ForEach(6..<23, id: \.self) { hour in
                        Text(String(format: "%02d:00", hour)).ff(10).foregroundStyle(Theme.muted)
                            .frame(width: 42, height: 30, alignment: .topLeading)
                    }
                }
                ForEach(days.indices, id: \.self) { index in
                    let day = days[index]
                    VStack(spacing: 0) {
                        Text(Fmt.mdWeekday.string(from: day)).ff(12, bold: true).frame(height: 28)
                        ZStack(alignment: .top) {
                            Rectangle().fill(Theme.blockedFill.opacity(0.4))
                            ForEach(0..<17, id: \.self) { i in
                                Rectangle().fill(Theme.muted.opacity(0.2)).frame(height: 1)
                                    .offset(y: CGFloat(i) * 30)
                            }
                            ForEach(occurrences.indices, id: \.self) { i in
                                let block = occurrences[i]
                                let start = max(block.start, day.addingHours(6))
                                let end = min(block.end, day.addingHours(23))
                                if end > start {
                                    Text(block.title).ff(10).lineLimit(2).multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: CGFloat(end.timeIntervalSince(start)/120))
                                        .background(Theme.blockedFill)
                                        .clipped()
                                        .offset(y: CGFloat(start.timeIntervalSince(day.addingHours(6))/120))
                                }
                            }
                            ForEach(seats[index]) { seat in
                                let star = recommended.contains(seat.suggested)
                                let selected = chosen.map { $0 >= seat.first && $0 <= seat.last } ?? false
                                Button {
                                    date = day
                                    clock = Int(seat.suggested.timeOfDayMinutes)
                                    choose(s, seat.suggested, reservations)
                                } label: {
                                    VStack(spacing: 1) {
                                        if star { Text("⭐").ff(11) }
                                        Text(Fmt.time.string(from: seat.first) + "–" + Fmt.time.string(from: seat.end))
                                            .ff(10, bold: true).lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(10, CGFloat(seat.end.timeIntervalSince(seat.first)/120) - 2))
                                    .background(Theme.section(TaskKinds.study), in: RoundedRectangle(cornerRadius: 4))
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Theme.ink : Theme.kind(TaskKinds.study), style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: star || selected ? [] : [3, 2])))
                                }.buttonStyle(.plain)
                                    .offset(y: CGFloat(seat.first.timeIntervalSince(day.addingHours(6))/120))
                                    .help("추천 시작 " + Fmt.time.string(from: seat.suggested) + " · 직접 입력으로 조정 가능")
                            }
                        }.frame(height: 510).clipped()
                    }.frame(maxWidth: .infinity)
                }
            }
            if seats.allSatisfy({ $0.isEmpty }) {
                Text("이번 주에 들어갈 빈 시간이 없어요. 다음 주를 확인하세요.").ff(12, bold: true).foregroundStyle(Theme.errorInk)
            }
        }
    }

    @ViewBuilder
    private func comparison(_ s: RecoveryPlanner.Source, _ at: Date) -> some View {
        let after = model.tasks.map { t -> TaskItem in
            if t.id != taskId { return t }
            return movedCopy(t, at)
        }
        PlanCompareView(before: model.tasks, after: after, blocks: model.prefs.effectiveBlocks,
                        days: [s.day, at.startOfDay], moved: [s.key])
    }

    private func movedCopy(_ task: TaskItem, _ at: Date) -> TaskItem {
        var copy = task
        let endAt = at.addingMinutes(minutes)
        if let sid = stepId {
            _ = copy.updateStep(sid) { step in
                step.plannedDate = at.startOfDay
                step.plannedStart = Int(at.timeOfDaySeconds)
                step.plannedEnd = Int(endAt.timeOfDaySeconds)
            }
        } else {
            copy.startTime = at
            copy.deadline = endAt
            copy.plannedDate = at.startOfDay
        }
        return copy
    }

    private func choose(_ s: RecoveryPlanner.Source, _ at: Date, _ reservations: [CalendarSlot]) {
        let c = check(s, at, reservations)
        chosen = c.available ? at : nil
        statusOK = c.available
        if c.available {
            status = "선택 \(Fmt.monthDayTime.string(from: at))–\(Fmt.time.string(from: at.addingMinutes(minutes)))"
        } else {
            status = "선택 불가 · " + c.reason
        }
    }

    private func changeWeek(_ d: Date) {
        let target = TimetableGeometry.monday(d)
        let limit = TimetableGeometry.monday(Date()).addingDays(7)
        if target > limit && target > week {
            askWeek = target
            return
        }
        setWeek(target)
    }

    private func setWeek(_ target: Date) {
        week = target
        chosen = nil
    }

    private func direct(_ s: RecoveryPlanner.Source, _ reservations: [CalendarSlot]) {
        guard let m = clock else {
            status = "날짜와 시각을 확인하세요."
            statusOK = false
            return
        }
        let target = TimetableGeometry.monday(date)
        let limit = TimetableGeometry.monday(Date()).addingDays(7)
        if target > limit && target > week {
            askWeek = target
            return
        }
        week = target
        choose(s, date.startOfDay.addingMinutes(m), reservations)
    }

    private func select(_ s: RecoveryPlanner.Source, _ reservations: [CalendarSlot]) {
        guard let at = chosen, check(s, at, reservations).available else {
            status = "초록색 시간을 선택하거나 직접 입력을 확인하세요."
            statusOK = false
            return
        }
        finish(MovePickerResult.Choice(taskId: taskId, stepId: stepId, start: at, minutes: minutes, rest: rest))
    }

    private func finish(_ choice: MovePickerResult.Choice?) {
        MovePickerResult.shared.choice = choice
        dialogs.open(returnDialog)
    }
}

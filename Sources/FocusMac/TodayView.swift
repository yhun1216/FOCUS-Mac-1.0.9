import SwiftUI
import FocusCore

// 오늘 page (Windows manager §1): TodayToolbar + one of four sheets.
// The page header (date + "오늘의 공부") belongs to RootView.

struct TodayView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayToolbar()
            GeometryReader { geo in
                ScrollView(.vertical) {
                    sheet(geo.size)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.top, 4)
                        .padding(.bottom, 12)
                }
                .modifier(MacPageEntrance())
                .id(ui.sheet)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear(perform: takePendingSheet)
        .onReceive(NotificationCenter.default.publisher(for: .focusOpenTodayGoals)) { _ in
            takePendingSheet()
        }
    }

    /// 공부 관리 → "오늘 목표" asks for the Goals sheet.
    private func takePendingSheet() {
        if AppModel.pendingTodaySheet == "goals" {
            AppModel.pendingTodaySheet = nil
            ui.sheet = .goals
        }
    }

    @ViewBuilder
    private func sheet(_ size: CGSize) -> some View {
        switch ui.sheet {
        case .goals:
            TodayGoalsSheet(viewport: size)
        case .important:
            TodayImportantSheet(viewport: size)
        case .briefing:
            TodayBriefingSheet(viewport: size)
        case .risk:
            TodayRiskSheet(viewport: size)
        }
    }
}

// MARK: - 1.1 Toolbar

struct TodayToolbar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared
    @State private var nightSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 0) {
                    tabs
                    Spacer(minLength: 16)
                    actions
                        .padding(.bottom, 2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    tabs
                    actions
                }
            }
            if model.focusActive {
                sessionRow
            }
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
                .padding(.bottom, 3)
        }
        .padding(.bottom, 8)
        .sheet(isPresented: $nightSheet) { NightModeView().environmentObject(model) }
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 3) {
            tab("오늘 목표", .goals, .neutral)
            tab("중요 일정", .important, .red)
            tab("오늘 브리핑", .briefing, .green)
            SheetTab(selected: ui.sheet == .risk, palette: .orange, action: { select(.risk) }) {
                RiskBadgeLabel()
            }
        }
        .fixedSize()
        .questTarget("today.tabs")
    }

    private func tab(_ title: String, _ kind: TodaySheetKind, _ palette: SheetPalette) -> some View {
        SheetTab(selected: ui.sheet == kind, palette: palette, action: { select(kind) }) {
            Text(title)
        }
    }

    private func select(_ kind: TodaySheetKind) {
        if ui.sheet == kind { return }
        ui.sheet = kind
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button(model.prefs.nightFor(model.todayStudyDay) == nil ? "밤샘하기" : "🌙 밤샘 중") { nightSheet = true }
                .focusButton()
                .questTarget("today.night")
            Button("공부 현황") {
                model.page = .study
            }
            .focusButton(size: 14)
            Button(model.todayClosed ? "오늘 결산 보기" : "오늘 공부 종료") {
                model.beginEndStudy(dialogs)
            }
            .focusButton(.burgundy, size: 14)
            if !model.focusActive {
                Button("집중 시작") {
                    dialogs.open(.focusTimer)
                }
                .focusButton(.primary, size: 14)
            }
        }
        .fixedSize()
    }

    private var sessionRow: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            Text(model.focusCountdown)
                .ff(24, bold: true)
                .monospacedDigit()
            Text(model.focusLabel)
                .ff(13)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            Button(model.focus?.isPaused == true ? "재개" : "일시정지") {
                if model.focus?.isPaused == true {
                    model.resumeFocus()
                } else {
                    model.pauseFocus()
                }
            }
            .focusButton(size: 14)
            Button("종료") {
                model.stopFocus()
            }
            .focusButton(size: 14)
        }
        .padding(.top, 3)
        .padding(.bottom, 4)
    }
}

// MARK: - 1.2 Sheet "오늘 목표"

struct TodayGoalsSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared
    var viewport: CGSize

    var body: some View {
        let rows = model.todayTimelineRows(model.now)
        VStack(alignment: .leading, spacing: 0) {
            if !model.prefs.onboardingDone && model.tasks.isEmpty {
                welcome
                    .padding(.bottom, 8)
            }
            TodayStatStrip(rows: rows, width: viewport.width)
            dailyGoal
            scheduleCard(rows)
        }
    }

    private var welcome: some View {
        VStack(spacing: 8) {
            QuestStartCard()
            FocusCard("FOCUS 시작하기") {
                Text("하루 목표와 공부 기록 방식을 설정하세요.").ff(13)
                HStack(spacing: 6) {
                    Button("초기 설정") { dialogs.open(.onboarding) }
                        .focusButton(.primary)
                    Button("단계별 튜토리얼") { dialogs.open(.tutorial) }
                        .focusButton()
                }
            }
        }
    }

    private var dailyGoal: some View {
        let actual = model.todayPlanMinutes
        let goal = model.prefs.goalFor(model.todayStudyDay)
        let ratio = goal > 0 ? Double(actual) / Double(goal) : 0
        let label = "\(WorkloadPlan.duration(actual)) / \(WorkloadPlan.duration(goal)) · \(TodayPalette.percent(ratio))"
        return HStack(alignment: .center, spacing: 10) {
            Battery(level: ratio, color: Theme.accent, height: 5)
            Text(label)
                .ff(12)
                .foregroundStyle(Theme.muted)
                .fixedSize()
        }
        .padding(.bottom, 8)
    }

    private func scheduleCard(_ rows: [TodayTimelineRow]) -> some View {
        return FocusCard("오늘의 일정  \(rows.count)") {
            if rows.isEmpty {
                Text("오늘 예정된 일정이 없어요.").ff(14).foregroundStyle(Theme.muted)
            } else {
                TodayGroupedRows(rows: rows, columns: TodayPaging.columns(viewport.width - 24), now: model.now)
            }
        }
    }
}

/// Four metric cells (UniformGrid 4 columns, 2 below 660).
struct TodayStatStrip: View {
    @EnvironmentObject var model: AppModel
    var rows: [TodayTimelineRow]
    var width: CGFloat

    private struct Stat: Identifiable {
        var id: Int
        var title: String
        var value: String
        var ink: Color
    }

    private var stats: [Stat] {
        let done = rows.filter { $0.done }.count
        let rate = rows.isEmpty ? "—" : TodayPalette.percent(Double(done) / Double(rows.count))
        let remaining = WorkloadPlan.minutesOn(model.activeTasks, model.todayStudyDay)
        return [
            Stat(id: 0, title: "오늘 일정 진행률", value: rate, ink: Theme.successInk),
            Stat(id: 1, title: "총 공부시간", value: WorkloadPlan.duration(model.todayPlanMinutes), ink: Theme.ink),
            Stat(id: 2, title: "일정 완료", value: "\(done) / \(rows.count)", ink: Theme.ink),
            Stat(id: 3, title: "남은 예상 공부", value: WorkloadPlan.duration(remaining), ink: Theme.ink)
        ]
    }

    var body: some View {
        TodayCardGrid(items: stats, columns: width >= 660 ? 4 : 2, spacing: 7) { stat in
            cell(stat)
        }
        .padding(.bottom, 5)
    }

    private func cell(_ stat: Stat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(stat.title)
                .font(MacAppearance.controlFont(12, strong: true))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 25, alignment: .leading)
            Text(stat.value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(stat.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minHeight: 32, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75).allowsHitTesting(false))
    }
}

/// TimelineRow: check box, title, schedule, progress, 집중 link and status.
struct TodayTimelineCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var row: TodayTimelineRow

    private var running: Bool {
        if row.official { return false }
        let slot = StudyTime.times(row.task, row.step)
        return StudyTime.inProgress(row.day, slot.0, slot.1, model.now)
    }

    private var urgent: Bool {
        row.official && !row.done && row.sort < model.now.addingDays(1)
    }

    private var status: (text: String, color: Color) {
        if row.done { return ("완료", Theme.successInk) }
        if row.official && row.sort < model.now { return ("기한 초과", Theme.errorInk) }
        if urgent { return ("마감 임박", Theme.errorInk) }
        if running { return ("예정 시간 중", Theme.successInk) }
        return ("대기", Theme.muted)
    }

    var body: some View {
        let state = status
        TodayKindBox(kind: row.task.displayKind,
                     fill: row.done ? TodayPalette.timelineDoneFill(row.task) : nil,
                     border: urgent ? Theme.errorInk : nil) {
            HStack(alignment: .center, spacing: 0) {
                TodayCheckBox(checked: row.done, help: row.done ? "완료 취소" : "완료") {
                    toggle(!row.done)
                }
                .disabled(row.task.removedFromSchedule || (row.task.archived && !row.done))
                .frame(width: 30, alignment: .leading)
                content
                Text(state.text)
                    .ff(12, bold: true)
                    .foregroundStyle(state.color)
                    .padding(.leading, 8)
                    .fixedSize()
            }
        }
        .contextMenu {
            if !row.task.archived {
                Button("진행률 / 상세 계획") { openEditor() }
                if row.task.countsAsStudy {
                    Button("집중 세션 시작") { startFocus() }
                        .disabled(row.done)
                }
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title)
                .ff(15, bold: true)
                .strikethrough(row.done)
                .foregroundStyle(row.done ? Theme.muted : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .help(row.title)
            Text(row.schedule)
                .ff(12)
                .foregroundStyle(Theme.muted)
            if !row.done && row.progress > 0 {
                Battery(level: Double(row.progress) / 100, color: Theme.ink(row.task.displayKind), height: 5)
                    .padding(.vertical, 3)
            }
            if !row.task.archived && !row.done && row.task.countsAsStudy {
                FocusLink("집중") { startFocus() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ done: Bool) {
        let r = row
        let m = model
        if let step = r.step {
            m.run({ options in m.setStepCompleted(r.task.id, step.id, done, options: options) })
        } else if r.official || r.task.effectiveKind == TaskKinds.study {
            m.run({ options in m.setCompleted(r.task.id, done, options: options) })
        } else {
            m.run({ options in m.setParentPlanCompleted(r.task.id, done, day: r.day, options: options) })
        }
    }

    private func openEditor() {
        if row.official {
            dialogs.open(.details(request: EditRequest(task: row.task, isNew: false), focusPlans: false))
        } else {
            dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id))
        }
    }

    private func startFocus() {
        model.startFocusReporting(taskId: row.task.id, stepId: row.step?.id)
    }
}

// MARK: - 1.3 Sheet "중요 일정" (UrgentOverview.Create with paging)

struct TodayImportantSheet: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var ui = TodayUIState.shared
    var viewport: CGSize

    private var active: [TaskItem] {
        model.activeTasks.filter { !$0.isCompleted }
    }

    private var important: [TaskItem] {
        let list = active.filter { TaskPriority.important($0.priority) }
        return list.enumerated().sorted { x, y in
            let ra = TaskPriority.rank(x.element.priority)
            let rb = TaskPriority.rank(y.element.priority)
            if ra != rb { return ra > rb }
            let da = TodayImportantSheet.when(x.element)
            let db = TodayImportantSheet.when(y.element)
            if da != db { return da < db }
            return x.offset < y.offset
        }.map { $0.element }
    }

    private var todayPlans: [StudyPlanRow] {
        let list = StudyPlanRow.due(active, model.todayStudyDay)
        return list.enumerated().sorted { x, y in
            let ra = TaskPriority.rank(x.element.task.priority)
            let rb = TaskPriority.rank(y.element.task.priority)
            if ra != rb { return ra > rb }
            let ca = WorkloadPlan.cutoff(x.element.task)
            let cb = WorkloadPlan.cutoff(y.element.task)
            if ca != cb { return ca < cb }
            return x.offset < y.offset
        }.map { $0.element }
    }

    private var due: [TaskItem] {
        let limit = model.now.addingDays(3)
        let list = active.filter { $0.effectiveKind != TaskKinds.study && WorkloadPlan.cutoff($0) <= limit }
        return list.enumerated().sorted { x, y in
            let ca = WorkloadPlan.cutoff(x.element)
            let cb = WorkloadPlan.cutoff(y.element)
            if ca != cb { return ca < cb }
            let ra = TaskPriority.rank(x.element.priority)
            let rb = TaskPriority.rank(y.element.priority)
            if ra != rb { return ra > rb }
            return x.offset < y.offset
        }.map { $0.element }
    }

    static func when(_ task: TaskItem) -> Date {
        task.effectiveKind == TaskKinds.study ? WorkloadPlan.defaultDay(task) : WorkloadPlan.cutoff(task)
    }

    private var capacity: Int {
        TodayPaging.capacity(width: viewport.width - 24, height: viewport.height, reserve: 55, row: 180, twoColumns: false)
    }

    var body: some View {
        let first = important
        let second = todayPlans
        let third = due
        let overdue = third.filter { WorkloadPlan.cutoff($0) <= model.now }.count
        let remaining = WorkloadPlan.minutesOn(active, model.todayStudyDay)
        HStack(alignment: .top, spacing: 8) {
            TodayImportantColumn(title: "중요한 할 일", ink: Theme.errorInk, countLine: "\(first.count)개 · 높은 우선순위 포함") {
                taskList(first, index: 0, empty: "중요한 미완료 일정이 없어요.")
            }
            TodayImportantColumn(title: "오늘 해야 할 일", ink: Theme.ink(TaskKinds.study), countLine: "\(second.count)개 · 남은 \(WorkloadPlan.duration(remaining))") {
                planList(second)
            }
            TodayImportantColumn(title: "3일 이내 마감 일정", ink: Theme.tone(.orange), countLine: "\(third.count)개 · 기한 도달/초과 \(overdue)개") {
                taskList(third, index: 2, empty: "3일 이내 마감 일정이 없어요.")
            }
        }
    }

    private func pageBinding(_ index: Int, _ count: Int) -> Binding<Int> {
        let cap = capacity
        return Binding<Int>(get: { TodayPaging.clamp(ui.importantPages[index], count, cap) }, set: { value in
            var pages = ui.importantPages
            pages[index] = value
            ui.importantPages = pages
        })
    }

    @ViewBuilder
    private func taskList(_ tasks: [TaskItem], index: Int, empty: String) -> some View {
        let binding = pageBinding(index, tasks.count)
        let visible = TodayPaging.slice(tasks, binding.wrappedValue, capacity)
        ForEach(visible) { task in
            TodayParentCard(task: task)
        }
        Pager(page: binding, pages: TodayPaging.pages(tasks.count, capacity), count: tasks.count)
        if tasks.isEmpty {
            Text(empty).ff(13).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder
    private func planList(_ rows: [StudyPlanRow]) -> some View {
        let binding = pageBinding(1, rows.count)
        let visible = TodayPaging.slice(rows, binding.wrappedValue, capacity)
        ForEach(visible) { row in
            TodayStudyCard(row: row)
        }
        Pager(page: binding, pages: TodayPaging.pages(rows.count, capacity), count: rows.count)
        if rows.isEmpty {
            Text("오늘 예정된 공부를 모두 끝냈어요.").ff(13).foregroundStyle(Theme.successInk)
        }
    }
}

struct TodayImportantColumn<Content: View>: View {
    var title: String
    var ink: Color
    var countLine: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ff(17, bold: true).foregroundStyle(ink)
                Text(countLine).ff(12).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 8)
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.managerSection, in: RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous))
    }
}

/// UrgentOverview ParentCard.
struct TodayParentCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var task: TaskItem

    private var study: Bool { task.effectiveKind == TaskKinds.study }

    private func deadlineStatus(_ date: Date, _ now: Date) -> String {
        if date <= now { return "기한 도달 · 초과" }
        let hours = date.timeIntervalSince(now) / 3600
        if hours < 24 { return "\(max(1, Int(hours.rounded(.up))))시간 남음" }
        return "D-\(now.daysUntil(date))"
    }

    var body: some View {
        let now = model.now
        let when = TodayImportantSheet.when(task)
        let postponed = PostponementLog.total(task)
        VStack(alignment: .leading, spacing: 2) {
            Text(task.effectiveKind + " · " + TaskPriority.display(task.priority))
                .ff(12, bold: TaskPriority.rank(task.priority) == 3)
                .foregroundStyle(TodayPalette.key(TaskPriority.ink(task.priority)))
            Text(task.title).ff(16, bold: true).fixedSize(horizontal: false, vertical: true)
            if postponed > 0 {
                Text((task.steps.isEmpty ? "" : "전체 공부 · ") + PostponementLog.badge(postponed))
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.errorInk)
            }
            if !task.subject.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(task.subject).ff(12).foregroundStyle(Theme.muted)
            }
            dateLine(when, now)
            details
            HStack(spacing: 4) {
                Button("진행률") { dialogs.open(.progress(taskId: task.id, stepId: nil)) }
                    .focusButton(size: 13, compact: true)
                Button("상세") { dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false)) }
                    .focusButton(size: 13, compact: true)
                if study {
                    Button("완료") { complete() }
                        .focusButton(size: 13, compact: true)
                }
            }
            .padding(.top, 6)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .padding(.bottom, 6)
    }

    private func dateLine(_ when: Date, _ now: Date) -> some View {
        let badge: String
        let badgeColor: Color
        let left: String
        if study {
            badge = StudyTime.dday(StudyTime.displayDay(task, nil, when, now), now)
            badgeColor = Theme.ink
            left = "\(Fmt.mdWeekday.string(from: when)) · \(task.overallProgress)%"
        } else {
            badge = deadlineStatus(when, now)
            badgeColor = TodayPalette.key(TaskItem.urgencyColorKey(when.timeIntervalSince(now) / 86400))
            left = Fmt.monthDayTime.string(from: when)
        }
        return HStack(alignment: .center) {
            Text(left).ff(15, bold: true)
            Spacer(minLength: 8)
            Text(badge).ff(21, bold: true).foregroundStyle(badgeColor)
        }
    }

    @ViewBuilder
    private var details: some View {
        if study {
            if let start = task.startTime {
                Text(StudyTime.range(start.secondsOfDay, task.deadline.secondsOfDay)).ff(12).foregroundStyle(Theme.muted)
            }
        } else {
            Text("공부 진행 \(task.overallProgress)%" + (task.steps.isEmpty ? "" : " · \(task.stepText)"))
                .ff(12)
                .foregroundStyle(Theme.muted)
            if let goal = task.goalDeadline {
                Text("내 목표 \(Fmt.monthDayTime.string(from: goal))").ff(12).foregroundStyle(Theme.muted)
            }
        }
    }

    private func complete() {
        let id = task.id
        let m = model
        m.run({ options in m.setCompleted(id, true, options: options) })
    }
}

/// UrgentOverview StudyCard (a due plan of today's study day).
struct TodayStudyCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var row: StudyPlanRow

    var body: some View {
        let now = model.now
        let reportDay = StudyTime.displayDay(row.task, row.step, row.day, now)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                TodayCheckBox(checked: false, help: "오늘 공부 완료") { complete() }
                Text(row.title).ff(15, bold: true).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .center) {
                Text("\(Fmt.md.string(from: row.day)) · \(row.percent)%").ff(15, bold: true)
                Spacer(minLength: 8)
                Text(StudyTime.dday(reportDay, now))
                    .ff(21, bold: true)
                    .foregroundStyle(TodayPalette.key(StudyTime.ddayColor(reportDay, now)))
            }
            if let step = row.step, let a = step.plannedStart, let b = step.plannedEnd {
                Text(StudyTime.range(a, b)).ff(12).foregroundStyle(Theme.muted)
            }
            if row.postponedCount > 0 {
                Text(PostponementLog.badge(row.postponedCount)).ff(15, bold: true).foregroundStyle(Theme.errorInk)
            }
            Text("남은 \(WorkloadPlan.duration(row.minutes)) · \(TaskPriority.display(row.task.priority))")
                .ff(12)
                .foregroundStyle(Theme.muted)
            Button("진행률 / 날짜") { dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id)) }
                .focusButton(size: 13, compact: true)
                .padding(.top, 6)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .padding(.bottom, 6)
    }

    private func complete() {
        let r = row
        let m = model
        if let step = r.step {
            m.run({ options in m.setStepCompleted(r.task.id, step.id, true, options: options) })
        } else if r.task.effectiveKind == TaskKinds.study {
            m.run({ options in m.setCompleted(r.task.id, true, options: options) })
        } else {
            let change = ProgressChange(stepId: nil, percent: 100, plannedDate: r.day)
            m.run({ options in m.applyProgress(r.task.id, [change], options: options) })
        }
    }
}

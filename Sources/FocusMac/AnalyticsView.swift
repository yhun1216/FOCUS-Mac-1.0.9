import SwiftUI
import FocusCore

// Agent D: 성과 분석 (inv-manager §8, ManagerDashboard.Analytics.cs) and its small popups
// (예상 / 실제 소요시간, 과목 공부시간, 일별 공부시간, 학기별 공부 기록, 개인 공부 패턴 · 예상시간).

private struct AnalyticsDay: Identifiable {
    var day: Date
    var minutes: Int
    var id: TimeInterval { day.timeIntervalSince1970 }
}

private struct AnalyticsSnapshot {
    var termMissing: Bool
    var term: AcademicPeriod?
    var end: Date
    var days: Int
    var names: [String]
    var totals: [String: Int]
    var period: StudyAnalytics.Period?
    var rows: [AnalyticsDay]
    var chart: [AnalyticsDay]
    var total: Int
    var week: Date
    var postponed: Int

    @MainActor
    static func build(_ model: AppModel, rangeDays: Int, offset: Int = 0) -> AnalyticsSnapshot {
        let today = StudyTime.studyDay(Date())
        var end = today.addingDays(-max(0, offset) * max(1, rangeDays))
        var days = rangeDays
        let term = model.analyticsTerm(today)
        let week = PostponementLog.weekStart(today)
        let postponed = PostponementLog.weeklyManualCount(model.tasks, today)
        if rangeDays == 0 {
            guard let t = term else {
                return AnalyticsSnapshot(termMissing: true, term: nil, end: today, days: 1, names: [], totals: [:], period: nil,
                                         rows: [], chart: [], total: 0, week: week, postponed: postponed)
            }
            let termEnd = (t.end ?? today).startOfDay
            let termStart = (t.start ?? today).startOfDay
            end = termEnd < today ? termEnd : today
            days = max(1, termStart.daysUntil(end) + 1)
        }
        var history = model.tasks.filter { $0.countsAsStudy }
        if rangeDays == 0, let t = term {
            history = history.filter { $0.termId == t.id || $0.termId == nil }
        }
        let first = end.addingDays(1 - days)
        let totals = SubjectStudyTotals.aggregate(history, from: first, to: end, term: rangeDays == 0 ? term : nil)
        let termSubjects = rangeDays == 0 ? (term?.subjects ?? []) : []
        let names = planningDistinct(termSubjects + Array(totals.keys)).sorted()
        let period = StudyAnalytics.summarize(history, model.prefs.dayResults, end: end, days: days, today: today, todayGoal: model.prefs.goalFor(today))
        var daily: [Date: Int] = [:]
        for t in history {
            for g in t.dailyGoals {
                let d = g.day.startOfDay
                if d >= first && d <= end {
                    daily[d, default: 0] += g.creditMinutes
                }
            }
        }
        var rows: [AnalyticsDay] = []
        for i in 0..<days {
            let d = first.addingDays(i)
            rows.append(AnalyticsDay(day: d, minutes: daily[d] ?? 0))
        }
        var chart = rows
        if days > 30 {
            chart = []
            var i = 0
            while i < rows.count {
                let chunk = rows[i..<min(rows.count, i + 7)]
                chart.append(AnalyticsDay(day: chunk.first?.day ?? first, minutes: chunk.reduce(0) { $0 + $1.minutes }))
                i += 7
            }
        }
        let total = rows.reduce(0) { $0 + $1.minutes }
        return AnalyticsSnapshot(termMissing: false, term: rangeDays == 0 ? term : nil, end: end, days: days, names: names, totals: totals,
                                 period: period, rows: rows, chart: chart, total: total, week: week, postponed: postponed)
    }
}

private enum AnalyticsPopup: String, Identifiable {
    case efficiency
    case subjects
    case daily
    case term
    case patterns

    var id: String { rawValue }
}

private func analyticsPercent(_ ratio: Double) -> String {
    String(format: "%.0f%%", (ratio * 100).rounded())
}

/// Goals that raised the credited progress in the range (ManagerWindow.CreditRows).
@MainActor
private func analyticsCreditRows(_ model: AppModel, end: Date, count: Int) -> [(task: TaskItem, goal: DailyStudyGoal)] {
    let last = end.startOfDay
    let first = last.addingDays(1 - count)
    var result: [(task: TaskItem, goal: DailyStudyGoal)] = []
    for t in model.tasks where t.countsAsStudy {
        for g in t.dailyGoals {
            let d = g.day.startOfDay
            if d < first || d > last { continue }
            if (g.creditCurrent ?? g.current) > (g.creditBaseline ?? g.baseline) {
                result.append((task: t, goal: g))
            }
        }
    }
    return result
}

// MARK: - Page

struct AnalyticsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared
    @State private var popup: AnalyticsPopup? = nil
    @State private var rangeOffset = 0

    private func snapshot() -> AnalyticsSnapshot {
        let days = state.analyticsDays
        let key = "\(days)|\(rangeOffset)|\(Int(Date().timeIntervalSince1970 / 60))"
        return PlanningMemo.shared.value(model, slot: "analytics", key: key) {
            AnalyticsSnapshot.build(model, rangeDays: days, offset: rangeOffset)
        }
    }

    var body: some View {
        let snap = snapshot()
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                tabs(snap)
                if snap.termMissing {
                    Text("현재 학기가 설정되지 않았어요.").ff(15, bold: true).foregroundStyle(Theme.ink)
                } else {
                    subjectCard(snap)
                    NightCarePeriod(from: snap.end.addingDays(1 - snap.days), to: snap.end)
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 8) {
                            overviewCard(snap)
                            habitsCard(snap)
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                        VStack(alignment: .leading, spacing: 8) {
                            chartCard(snap)
                            reportButtons
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $popup) { p in
            popupView(p, snap)
                .environmentObject(model)
                .environmentObject(dialogs)
        }
    }

    // MARK: Tabs

    private func tabs(_ snap: AnalyticsSnapshot) -> some View {
        HStack(spacing: 3) {
            rangeTab(7, "7일간")
            rangeTab(30, "30일간")
            rangeTab(0, "이번 학기")
            if state.analyticsDays > 0 {
                Button("‹") { rangeOffset += 1 }.focusButton()
                Text(Fmt.md.string(from: snap.end.addingDays(1 - snap.days)) + "–" + Fmt.md.string(from: snap.end)).ff(12)
                Button("›") { rangeOffset = max(0, rangeOffset - 1) }.focusButton().disabled(rangeOffset == 0)
            }
            if snap.termMissing {
                Button("학기 설정") { dialogs.open(.periods) }
                    .focusButton()
                    .padding(.leading, 6)
            }
            Spacer(minLength: 0)
        }
    }

    private func rangeTab(_ days: Int, _ title: String) -> some View {
        SheetTab(selected: state.analyticsDays == days, palette: .neutral, action: {
            state.analyticsDays = days
            rangeOffset = 0
            state.analyticsSubject = nil
        }) {
            Text(title)
        }
    }

    // MARK: Cards

    private func subjectCard(_ snap: AnalyticsSnapshot) -> some View {
        let title = snap.term.map { $0.title + " · 과목별 공부시간" } ?? "과목별 공부시간"
        let selected = state.analyticsSubject
        let shown = snap.names.filter { selected == nil || $0 == selected }
        return FocusCard(title) {
            PlanningChoice(options: ["전체 과목"] + snap.names, selection: subjectBinding(snap), width: 260)
                .padding(.bottom, 6)
            ForEach(shown, id: \.self) { name in
                AddLine(label: name, value: WorkloadPlan.duration(snap.totals[name] ?? 0))
                Battery(level: Double(snap.totals[name] ?? 0) / Double(max(1, snap.totals.values.max() ?? 1)), color: Theme.accent, height: 5)
            }
            if snap.names.isEmpty {
                Text("과목별 공부 기록 없음").ff(13).foregroundStyle(Theme.muted)
            }
        }
    }

    private func subjectBinding(_ snap: AnalyticsSnapshot) -> Binding<String> {
        Binding(get: {
            if let s = state.analyticsSubject, snap.names.contains(s) { return s }
            return "전체 과목"
        }, set: { value in
            state.analyticsSubject = value == "전체 과목" ? nil : value
        })
    }

    @ViewBuilder
    private func overviewCard(_ snap: AnalyticsSnapshot) -> some View {
        if let p = snap.period {
            FocusCard("기간 성과") {
                AddLine(label: "총 공부시간", value: WorkloadPlan.duration(p.minutes))
                AddLine(label: "기록 있는 날짜", value: "\(p.activeDays)/\(snap.days)일")
                AddLine(label: "계획 완료", value: "\(p.completed)/\(p.planned)")
                AddLine(label: "이전 동일 기간 대비", value: p.minutes >= p.previousMinutes
                        ? "+" + WorkloadPlan.duration(p.minutes - p.previousMinutes)
                        : "−" + WorkloadPlan.duration(p.previousMinutes - p.minutes))
                if p.goalDays > 0 && p.goalMinutes > 0 {
                    AddLine(label: "목표 달성률 (목표 확인 \(p.goalDays)일)", value: analyticsPercent(Double(p.goalStudyMinutes) / Double(p.goalMinutes)))
                }
                if let average = p.closedAverage {
                    AddLine(label: "평균 확정 성적 (\(p.closedDays)일)", value: String(format: "%.1f / 100", average))
                } else {
                    Text("같은 산식의 확정 성적표가 아직 없습니다.").ff(13).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func habitsCard(_ snap: AnalyticsSnapshot) -> some View {
        let today = StudyTime.studyDay(Date())
        return FocusCard("이번 주 할 일 미룬 횟수") {
            AddLine(label: "\(Fmt.md.string(from: snap.week))–\(Fmt.md.string(from: snap.week.addingDays(6)))",
                    value: "\(snap.postponed)회",
                    color: snap.postponed > 0 ? Theme.advisoryInk : Theme.ink)
            Text(PostponementLog.weeklyComment(snap.postponed, today))
                .ff(14)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chartCard(_ snap: AnalyticsSnapshot) -> some View {
        let first = snap.end.addingDays(1 - snap.days)
        let average = snap.total / max(1, snap.days)
        return FocusCard("\(Fmt.md.string(from: first))–\(Fmt.md.string(from: snap.end)) · 공부시간") {
            AddLine(label: "일평균", value: WorkloadPlan.duration(average))
            AnalyticsBarChart(rows: snap.chart, days: snap.days)
                .padding(.top, 4)
                .padding(.bottom, 3)
            FocusLink("일별 공부시간") { popup = .daily }
        }
    }

    private var reportButtons: some View {
        PlanningFlow(spacing: 6) {
            Button("예상 / 실제 소요시간") { popup = .efficiency }
                .focusButton()
            Button("과목 공부시간") { popup = .subjects }
                .focusButton()
            if state.analyticsDays == 0 {
                Button("학기별 공부 기록") { popup = .term }
                    .focusButton()
            }
            Button("개인 공부 패턴 · 예상시간") { popup = .patterns }
                .focusButton()
        }
    }

    // MARK: Popups

    @ViewBuilder
    private func popupView(_ p: AnalyticsPopup, _ snap: AnalyticsSnapshot) -> some View {
        switch p {
        case .efficiency:
            AnalyticsEfficiencyPopup(end: snap.end, count: snap.days)
        case .subjects:
            AnalyticsSubjectsPopup(end: snap.end, count: snap.days)
        case .daily:
            AnalyticsDailyPopup(rows: snap.rows, total: snap.total, previous: snap.period?.previousMinutes ?? 0)
        case .term:
            AnalyticsTermPopup(termId: snap.term?.id)
        case .patterns:
            AnalyticsPatternsPopup(end: snap.end)
        }
    }
}

// MARK: - Bar chart (UniformGrid, height 88)

private struct AnalyticsBarChart: View {
    var rows: [AnalyticsDay]
    var days: Int

    var body: some View {
        let maxValue = max(1, rows.map { $0.minutes }.max() ?? 0)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(rows) { row in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Theme.accent)
                        .frame(height: barHeight(row.minutes, maxValue))
                    Text(showLabel(row.day) ? "\(DotNetDate.calendar.component(.day, from: row.day))" : "")
                        .ff(10)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .frame(height: 16)
                }
                .padding(.horizontal, 1)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .help("\(Fmt.md.string(from: row.day)) · \(WorkloadPlan.duration(row.minutes))")
            }
        }
        .frame(height: 88)
    }

    private func barHeight(_ minutes: Int, _ maxValue: Int) -> CGFloat {
        if minutes <= 0 { return 0 }
        return max(2, 65 * CGFloat(minutes) / CGFloat(maxValue))
    }

    private func showLabel(_ day: Date) -> Bool {
        days == 7 || days > 30 || day.dotNetWeekday == 1
    }
}

// MARK: - 예상 / 실제 소요시간

private struct AnalyticsEfficiencyPopup: View {
    var end: Date
    var count: Int
    @EnvironmentObject var model: AppModel

    var body: some View {
        let c = StudyAnalytics.compare(analyticsCreditRows(model, end: end, count: count).map { $0.goal })
        DialogFrame("예상 / 실제 소요시간", width: 660) {
            FocusCard("예상시간과 실제 소요시간") {
                AddLine(label: "완료 분량의 원래 예상시간", value: WorkloadPlan.duration(c.estimated))
                if c.enteredSegments == 0 {
                    Text("실제 소요시간을 입력한 공부부터 비교할 수 있어요. 예상시간은 실제 측정값으로 표시하지 않습니다.")
                        .ff(13)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    AddLine(label: "실제 입력한 분량의 예상시간", value: WorkloadPlan.duration(c.comparableExpected))
                    AddLine(label: "그 분량의 실제 소요시간", value: WorkloadPlan.duration(c.comparableActual))
                    AddLine(label: c.difference < 0 ? "예상보다 절약" : c.difference > 0 ? "예상보다 더 소요" : "예상과 동일",
                            value: WorkloadPlan.duration(abs(c.difference)),
                            color: c.difference <= 0 ? Theme.successInk : Theme.advisoryInk)
                    if let ratio = c.ratio {
                        AddLine(label: "예상 대비 실제 시간", value: analyticsPercent(ratio))
                    }
                }
            }
        }
    }
}

// MARK: - 과목 공부시간

private struct AnalyticsSubjectsPopup: View {
    var end: Date
    var count: Int
    @EnvironmentObject var model: AppModel

    private var totals: [(name: String, minutes: Int)] {
        var map: [String: Int] = [:]
        var order: [String] = []
        for row in analyticsCreditRows(model, end: end, count: count) {
            let credit = row.goal.creditSubject ?? row.task.subject
            let name = credit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "미분류" : credit
            if map[name] == nil { order.append(name) }
            map[name, default: 0] += row.goal.creditMinutes
        }
        let list = order.map { (name: $0, minutes: map[$0] ?? 0) }
        return list.sorted { $0.minutes > $1.minutes }
    }

    var body: some View {
        let list = totals
        let maxValue = max(1, list.map { $0.minutes }.max() ?? 0)
        DialogFrame("과목 공부시간", width: 660) {
            FocusCard("과목 공부시간") {
                ForEach(0..<list.count, id: \.self) { i in
                    AddLine(label: list[i].name, value: WorkloadPlan.duration(list[i].minutes))
                    Battery(level: Double(list[i].minutes) / Double(maxValue), color: Theme.accent, height: 5)
                        .padding(.top, 8)
                        .padding(.bottom, 7)
                }
                if list.isEmpty {
                    Text("진척 기록 없음").ff(13).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

// MARK: - 일별 공부시간 (paged, 10 per page)

private struct AnalyticsDailyPopup: View {
    var rows: [AnalyticsDay]
    var total: Int
    var previous: Int
    @State private var page = 0

    init(rows: [AnalyticsDay], total: Int, previous: Int) {
        self.rows = rows
        self.total = total
        self.previous = previous
    }

    var body: some View {
        let maxValue = max(1, rows.map { $0.minutes }.max() ?? 0)
        let pages = max(1, (rows.count + 9) / 10)
        let current = min(page, pages - 1)
        let slice = Array(rows.dropFirst(current * 10).prefix(10))
        DialogFrame("일별 공부시간", width: 660) {
            AddLine(label: "기간 합계", value: WorkloadPlan.duration(total))
            AddLine(label: "이전 동일 기간", value: WorkloadPlan.duration(previous))
            ForEach(slice) { row in
                VStack(alignment: .leading, spacing: 0) {
                    AddLine(label: Fmt.mdWeekday.string(from: row.day), value: row.minutes == 0 ? "기록 없음" : WorkloadPlan.duration(row.minutes))
                    Battery(level: Double(row.minutes) / Double(maxValue), color: Theme.accent, height: 5)
                        .padding(.top, 4)
                        .padding(.bottom, 5)
                }
            }
            Pager(page: $page, pages: pages, count: rows.count)
        }
    }
}

// MARK: - 학기별 공부 기록 (550×620)

private struct AnalyticsTermPopup: View {
    var termId: String?
    @EnvironmentObject var model: AppModel
    @State private var loaded = false
    @State private var period = "전체 학기"
    @State private var subject = "전체 과목"
    @State private var page = 0
    @State private var assigning: String? = nil
    @State private var assignChoice = "미지정"
    @State private var status = ""

    init(termId: String?) {
        self.termId = termId
    }

    private var terms: [AcademicPeriod] {
        model.prefs.academicPeriods.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    private var selectedTerm: AcademicPeriod? {
        terms.first { $0.title == period }
    }

    private var scopedTasks: [TaskItem] {
        let all = model.tasks.filter { $0.countsAsStudy }
        if period == "전체 학기" { return all }
        if period == "미지정 학기" { return all.filter { $0.termId == nil } }
        guard let term = selectedTerm else { return all }
        return all.filter { t in
            t.termId == term.id || (t.termId == nil && t.dailyGoals.contains { term.covers($0.day) })
        }
    }

    var body: some View {
        let term = selectedTerm
        let tasks = scopedTasks
        let from = term?.start ?? Date.distantPast
        let to = term?.end ?? Date.distantFuture
        let totals = SubjectStudyTotals.aggregate(tasks, from: from, to: to, term: term)
        let names = planningDistinct((term?.subjects ?? []) + Array(totals.keys)).sorted()
        let shownNames = names.filter { subject == "전체 과목" || $0 == subject }
        let sum = shownNames.reduce(0) { $0 + (totals[$1] ?? 0) }
        let filtered = subject == "전체 과목" ? tasks : tasks.filter { t in
            t.subject == subject || t.dailyGoals.contains { $0.creditSubject == subject }
        }
        let ordered = filtered.sorted { $0.deadline > $1.deadline }
        let doneCount = filtered.filter { $0.isCompleted }.count
        let pages = max(1, (ordered.count + 9) / 10)
        let current = min(page, pages - 1)
        let slice = Array(ordered.dropFirst(current * 10).prefix(10))
        DialogFrame("학기별 공부 기록", width: 550) {
            FormField("기간") {
                PlanningChoice(options: ["전체 학기", "미지정 학기"] + terms.map { $0.title }, selection: $period)
            }
            FormField("과목") {
                PlanningChoice(options: ["전체 과목"] + names, selection: $subject)
            }
            Text("총 공부시간 " + WorkloadPlan.duration(sum)).ff(18, bold: true).foregroundStyle(Theme.ink)
            ForEach(shownNames, id: \.self) { name in
                Text(name + " · " + WorkloadPlan.duration(totals[name] ?? 0)).ff(14).foregroundStyle(Theme.ink)
            }
            Text("일정 \(filtered.count)개 · 완료 \(doneCount)개").ff(13).foregroundStyle(Theme.muted)
            ForEach(slice) { t in
                taskRow(t)
            }
            Pager(page: $page, pages: pages, count: ordered.count)
            StatusText(text: status)
        }
        .onAppear {
            if loaded { return }
            loaded = true
            if let id = termId, let t = model.prefs.academicPeriods.first(where: { $0.id == id }) {
                period = t.title
            }
        }
    }

    @ViewBuilder
    private func taskRow(_ t: TaskItem) -> some View {
        HStack(spacing: 9) {
            Text(t.title + " · " + t.effectiveKind).ff(13).foregroundStyle(Theme.ink)
            FocusLink("학기 지정") {
                assigning = t.id
                assignChoice = model.prefs.academicPeriods.first { $0.id == t.termId }?.title ?? "미지정"
            }
        }
        if assigning == t.id {
            HStack(spacing: 6) {
                PlanningChoice(options: ["미지정"] + model.prefs.academicPeriods.map { $0.title }, selection: $assignChoice, width: 220)
                Button("저장") { assign(t) }
                    .focusButton(.primary, compact: true)
                Button("취소") { assigning = nil }
                    .focusButton(compact: true)
            }
        }
    }

    private func assign(_ t: TaskItem) {
        guard model.canPlanChanges else {
            status = "저장 상태를 먼저 복구하세요."
            return
        }
        guard let original = model.task(t.id) else { return }
        var draft = original
        draft.termId = model.prefs.academicPeriods.first { $0.title == assignChoice }?.id
        let r = model.commitTaskDetails(draft, isNew: false, previous: original)
        if r.ok {
            assigning = nil
            status = ""
        } else {
            status = r.message
        }
    }
}

// MARK: - 개인 공부 패턴 · 예상시간

private struct AnalyticsPatternsPopup: View {
    var end: Date
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        let history = model.tasks.filter { $0.countsAsStudy }
        DialogFrame("개인 공부 패턴 · 예상시간", width: 660) {
            patternCard(history)
            estimateCard(history)
        }
    }

    private func patternCard(_ history: [TaskItem]) -> some View {
        let typical = AcademicAssistant.typicalDay(history, end)
        let weekdays = AcademicAssistant.patterns(history, end)
        let bands = AcademicAssistant.timePatterns(history, end)
        let moved = mostMoved(history)
        let best = bestTimerBand()
        return FocusCard("개인 공부 패턴 · 최근 30일") {
            AddLine(label: "기록이 있는 날의 중앙값", value: typical.map { WorkloadPlan.duration($0) } ?? "자료 부족 (5일 필요)")
            ForEach(0..<weekdays.count, id: \.self) { i in
                let w = weekdays[i]
                AddLine(label: StudyAvailability.dayLabel(w.day) + "요일 계획 완료",
                        value: "\(w.done)/\(w.total) · " + analyticsPercent(Double(w.done) / Double(max(1, w.total))))
            }
            if weekdays.isEmpty {
                Text("확정한 공부일이 쌓이면 요일별 완료율을 보여줍니다.").ff(13).foregroundStyle(Theme.muted)
            }
            if let moved {
                AddLine(label: "가장 자주 미룬 과목", value: moved, color: Theme.advisoryInk)
            }
            ForEach(0..<bands.count, id: \.self) { i in
                let b = bands[i]
                AddLine(label: b.label + " 예정 공부 완료",
                        value: "\(b.done)/\(b.total) · " + analyticsPercent(Double(b.done) / Double(max(1, b.total))))
            }
            if bands.isEmpty {
                Text("시간대별 계획 완료율은 이 버전부터 기록한 시간 지정 계획에 표시됩니다.").ff(12).foregroundStyle(Theme.muted)
            }
            if let best {
                if !best.isEmpty {
                    AddLine(label: "타이머 기록이 많은 시간대", value: best)
                }
            } else {
                Text("시간대 분석은 타이머 3회 이상 기록 시 표시합니다.").ff(12).foregroundStyle(Theme.muted)
            }
        }
    }

    private func estimateCard(_ history: [TaskItem]) -> some View {
        let learned = Personalization.learn(history, model.prefs, end)
        let samples = Personalization.samples(history, from: end.addingDays(-29), until: end)
        return FocusCard("예상시간 학습 · 최근 90일") {
            ForEach(0..<min(4, learned.count), id: \.self) { i in
                let item = learned[i]
                AddLine(label: item.subject + " · " + item.type,
                        value: item.count >= 3 ? "\(item.minutes)분 추천 (\(item.count)건)" : "학습 중 (\(item.count)/3)")
            }
            if learned.isEmpty {
                Text("실소요시간을 입력한 완료 기록이 아직 부족해요.").ff(13).foregroundStyle(Theme.muted)
            }
            if !samples.isEmpty {
                let error = Double(samples.reduce(0) { $0 + abs($1.actual - $1.expected) }) / Double(samples.count)
                AddLine(label: "30일 계획시간 오차", value: String(format: "%.0f분 (평균 절대오차)", error))
                AddLine(label: "30일 실제 / 계획",
                        value: WorkloadPlan.duration(samples.reduce(0) { $0 + $1.actual }) + " / " + WorkloadPlan.duration(samples.reduce(0) { $0 + $1.expected }))
            }
            FocusLink("개인화 데이터 관리") { dialogs.open(.personalization) }
        }
    }

    /// "{subject} · {n}회" for the most often (manually) postponed subject in 30 days.
    private func mostMoved(_ history: [TaskItem]) -> String? {
        let last = end.startOfDay
        let first = last.addingDays(-29)
        var counts: [String: Int] = [:]
        var order: [String] = []
        for t in history {
            for e in t.postponements where PostponementLog.isManual(e) {
                let d = PostponementLog.eventDay(e)
                if d < first || d > last { continue }
                let name = t.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "미분류" : t.subject
                if counts[name] == nil { order.append(name) }
                counts[name, default: 0] += 1
            }
        }
        var best: String?
        var bestCount = 0
        for name in order where (counts[name] ?? 0) > bestCount {
            best = name
            bestCount = counts[name] ?? 0
        }
        guard let name = best else { return nil }
        return "\(name) · \(bestCount)회"
    }

    /// nil when fewer than 3 timer records; "" when no minutes; otherwise "{band} · {dur}".
    private func bestTimerBand() -> String? {
        let lower = StudyTime.dayStart(end.startOfDay.addingDays(-29))
        let upper = StudyTime.dayStart(end.startOfDay.addingDays(1))
        let records = model.prefs.focusRecords.filter { r in
            !r.manual && r.end > r.start && r.end > lower && r.start < upper
        }
        if records.count < 3 { return nil }
        let intervals = records.map { r -> (Date, Date) in (r.start, r.end) }
        let bands: [(from: Int, to: Int, label: String)] = [(0, 6, "00–06시"), (6, 12, "06–12시"), (12, 18, "12–18시"), (18, 24, "18–24시")]
        var bestLabel = ""
        var bestMinutes = -1.0
        for band in bands {
            var minutes = 0.0
            for i in 0..<30 {
                let day = end.startOfDay.addingDays(i - 29 + (band.from == 0 ? 1 : 0))
                let start = day.addingHours(Double(band.from))
                let stop = day.addingHours(Double(band.to))
                let a = start < lower ? lower : start
                let b = stop > upper ? upper : stop
                if b > a {
                    minutes += FocusMetrics.unionMinutes(intervals, a, b)
                }
            }
            if minutes > bestMinutes {
                bestMinutes = minutes
                bestLabel = band.label
            }
        }
        if bestMinutes <= 0 { return "" }
        return bestLabel + " · " + WorkloadPlan.duration(Int(bestMinutes.rounded()))
    }
}

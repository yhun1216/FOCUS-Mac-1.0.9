import SwiftUI
import AppKit
import FocusCore

// 오늘 브리핑 / 마감 위험도 sheets (Windows manager §1.4, §1.5) and the
// 오늘 결산 page (§7).

/// Shared placeholder for screens that phase 2 rebuilds (kept for other areas).
struct PhaseTwoPlaceholder: View {
    var title: String
    var detail: String
    var closable = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Text(title).ff(20, bold: true)
            Text(detail).ff(14).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if closable {
                Button("닫기") { dismiss() }
                    .focusButton()
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(30)
        .frame(minWidth: 420, minHeight: 200)
    }
}

// MARK: - 1.4 Sheet "오늘 브리핑"

struct TodayBriefingSheet: View {
    @EnvironmentObject var model: AppModel
    var viewport: CGSize

    var body: some View {
        let report = model.briefing()
        let closed = model.todayClosed
        VStack(alignment: .leading, spacing: 8) {
            BriefingFeedbackCard()
            NightCareMorning()
            BriefingActionCard(advice: report.advice, closed: closed)
            BriefingCharts(report: report, closed: closed, width: viewport.width)
            aheadCard(report)
            deadlineCard(report)
        }
    }

    private func todayCard(_ report: BriefingData.Snapshot) -> some View {
        FocusCard("오늘 일정") {
            if report.today.rows.isEmpty {
                Text("등록된 일정이 없어요.").ff(14).foregroundStyle(Theme.muted)
            } else {
                ForEach(Array(report.today.rows.enumerated()), id: \.offset) { _, row in
                    BriefingRowView(row: row, studyDay: report.studyDay)
                }
            }
        }
    }

    private func aheadCard(_ report: BriefingData.Snapshot) -> some View {
        FocusCard("앞으로 3일") {
            ForEach(Array(report.ahead.enumerated()), id: \.offset) { index, day in
                if index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.top, 5).padding(.bottom, 4)
                }
                aheadHeading(day)
                if day.rows.isEmpty {
                    Text("예정 일정 없음").ff(12).foregroundStyle(Theme.muted)
                } else {
                    ForEach(Array(day.rows.enumerated()), id: \.offset) { _, row in
                        BriefingRowView(row: row, studyDay: report.studyDay)
                    }
                }
            }
        }
    }

    private func aheadHeading(_ day: BriefingData.Day) -> some View {
        let weekday = StudyAvailability.dayLabel(day.date.dotNetWeekday)
        var text = "\(Fmt.md.string(from: day.date)) (\(weekday)) · \(day.rows.count)개"
        if day.unknown > 0 { text += " · 미설정 \(day.unknown)" }
        return HStack {
            Text(text).ff(13, bold: true)
            Spacer()
            Text(WorkloadPlan.duration(day.load))
                .ff(12, bold: true)
                .foregroundStyle(TodayPalette.key(BriefingData.loadColor(day)))
        }
        .padding(.top, 4)
        .padding(.bottom, 3)
    }

    private func deadlineCard(_ report: BriefingData.Snapshot) -> some View {
        FocusCard("다가오는 마감") {
            if report.deadlines.isEmpty {
                Text("5일 이내 마감 일정이 없어요.").ff(14).foregroundStyle(Theme.muted)
            } else {
                ForEach(report.deadlines) { task in
                    BriefingDeadlineView(task: task)
                }
            }
        }
    }
}

struct BriefingFeedbackCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let counts = model.todayCounts()
        let message = model.prefs.coachEnabled ? model.coachMessage : "오늘 계획 \(counts.done)/\(counts.total) 완료"
        FocusCard("오늘의 피드백") {
            Text(message).ff(16, bold: true).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 추천 행동 (AcademicDashboard.AddAcademicBriefing).
struct BriefingActionCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var advice: String
    var closed: Bool

    var body: some View {
        let risk = model.riskAssessment().first { $0.level >= 2 }
        let next = (closed || model.focusActive) ? nil : model.recommendation()
        FocusCard("추천 행동") {
            Text(advice).ff(14, bold: true).fixedSize(horizontal: false, vertical: true)
            if let risk {
                Text("마감 주의: \(risk.task.title) · \(risk.message)")
                    .ff(12, bold: true)
                    .foregroundStyle(risk.level >= 3 ? Theme.tone(.red) : Theme.riskAmber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            state(next)
            actions(next)
        }
    }

    @ViewBuilder
    private func state(_ next: AcademicAssistant.Next?) -> some View {
        if closed {
            Text("오늘 결산이 완료되었습니다.").ff(13)
        } else if model.focusActive {
            Text("집중 세션 진행 중 · " + model.focusTarget).ff(13, bold: true)
        } else if let next {
            Text("지금 추천: \(next.title) · 가능 \(WorkloadPlan.duration(next.available))")
                .ff(13, bold: true)
                .foregroundStyle(Theme.ink(next.task.effectiveKind))
                .help(next.reason)
        } else {
            Text(model.noRecommendationText()).ff(13).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actions(_ next: AcademicAssistant.Next?) -> some View {
        HStack(spacing: 6) {
            if let next {
                Button("계획 보기") {
                    dialogs.open(.progress(taskId: next.task.id, stepId: next.step?.id))
                }
                .focusButton()
                let enabled = model.prefs.focusMinutes <= next.available
                Button("지금 집중") { focusNow(next) }
                    .focusButton(.primary)
                    .disabled(!enabled)
                    .help(enabled ? "현재 설정한 집중 시간으로 시작" : "집중 시간 설정이 남은 연속 여유보다 깁니다.")
            }
            Button("갑작스러운 일정 · 재계획") {
                dialogs.open(.replan)
            }
            .focusButton()
        }
        .padding(.top, 3)
    }

    private func focusNow(_ next: AcademicAssistant.Next) {
        guard let current = model.recommendation() else {
            model.notify("추천 또는 가능 시간이 바뀌었어요. 다시 확인해 주세요.")
            return
        }
        let sameTask = current.task.id == next.task.id
        let sameStep = current.step?.id == next.step?.id
        let enough = current.available >= model.prefs.focusMinutes
        if model.focusActive || model.todayClosed || !sameTask || !sameStep || !enough {
            model.notify("추천 또는 가능 시간이 바뀌었어요. 다시 확인해 주세요.")
            return
        }
        model.startFocusReporting(taskId: current.task.id, stepId: current.step?.id)
    }
}

/// Chart row: 3 columns ≥ 810, 2 ≥ 530, else 1.
struct BriefingCharts: View {
    var report: BriefingData.Snapshot
    var closed: Bool
    var width: CGFloat

    var body: some View {
        let columns = width >= 810 ? 3 : (width >= 530 ? 2 : 1)
        TodayCardGrid(items: [TodayIndex(id: 0), TodayIndex(id: 1), TodayIndex(id: 2)], columns: columns, spacing: 8) { item in
            chart(item.id)
        }
    }

    @ViewBuilder
    private func chart(_ index: Int) -> some View {
        switch index {
        case 0: completion
        case 1: timeChart
        default: loadChart
        }
    }

    private var completion: some View {
        let count = report.today.rows.count
        let done = report.today.done
        let rate = count == 0 ? 0 : Double(done) / Double(count)
        return FocusCard("오늘 일정 달성") {
            Text(count == 0 ? "—" : TodayPalette.percent(rate)).ff(24, bold: true)
            Battery(level: rate, color: Theme.tone(.green), height: 9)
                .padding(.top, 3)
                .padding(.bottom, 4)
            Text("\(done)/\(count) 완료" + (closed ? " · 결산 완료" : "")).ff(12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var timeChart: some View {
        let scale = Double(max(1, max(report.planned, report.credited)))
        return FocusCard("예정 대비 공부시간") {
            BriefingChartLine(title: "예정", value: WorkloadPlan.duration(report.planned), fraction: Double(report.planned) / scale, color: Theme.accent)
            BriefingChartLine(title: "공부", value: WorkloadPlan.duration(report.credited), fraction: Double(report.credited) / scale, color: Theme.tone(.green))
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var loadChart: some View {
        let scale = Double(max(1, report.ahead.map { max($0.load, $0.capacity) }.max() ?? 0))
        let labels = ["내일", "모레", "3일 후"]
        return FocusCard("향후 3일 공부 부하") {
            ForEach(Array(report.ahead.enumerated()), id: \.offset) { index, day in
                BriefingChartLine(title: "\(labels[min(index, 2)]) \(Fmt.md.string(from: day.date))",
                                  value: WorkloadPlan.duration(day.load),
                                  fraction: Double(day.load) / scale,
                                  color: TodayPalette.key(BriefingData.loadColor(day)))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct BriefingChartLine: View {
    var title: String
    var value: String
    var fraction: Double
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).ff(12).foregroundStyle(Theme.muted)
                Spacer()
                Text(value).ff(12, bold: true)
            }
            Battery(level: fraction.isFinite ? fraction : 0, color: color, height: 7)
                .padding(.top, 3)
                .padding(.bottom, 4)
        }
    }
}

/// BriefingRow.
struct BriefingRowView: View {
    @EnvironmentObject var dialogs: DialogCenter
    var row: BriefingData.Row
    var studyDay: Date

    private var status: (text: String, color: Color) {
        if row.moved { return ("이동", Theme.tone(.orange)) }
        if row.done { return ("✓ 완료", Theme.tone(.green)) }
        if row.day == studyDay { return ("미완료", Theme.muted) }
        return ("예정", Theme.muted)
    }

    var body: some View {
        let state = status
        let detail = row.caption + " · " + row.time
        let clickable = !row.task.archived && !row.moved
        TodayKindBox(kind: row.task.displayKind,
                     fill: row.done ? TodayPalette.briefingDoneFill(row.task.displayKind) : nil,
                     horizontal: 7,
                     vertical: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .ff(14, bold: true)
                    .foregroundStyle(row.done ? Theme.muted : Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(row.title)
                Spacer(minLength: 5)
                Text(state.text).ff(11, bold: true).foregroundStyle(state.color).fixedSize()
            }
            Text(detail)
                .ff(11)
                .foregroundStyle(Theme.ink(row.task.displayKind))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(detail)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if clickable { open() }
        }
        .onHover { inside in
            if clickable {
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
        }
        .padding(.bottom, 4)
    }

    private func open() {
        if row.order == 2 && !row.task.isCompleted {
            dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id))
        } else {
            dialogs.open(.details(request: EditRequest(task: row.task, isNew: false), focusPlans: false))
        }
    }
}

/// BriefingDeadline.
struct BriefingDeadlineView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var task: TaskItem

    var body: some View {
        let now = model.now
        let deadline = WorkloadPlan.cutoff(task)
        let color = TodayPalette.key(TaskItem.urgencyColorKey(deadline.timeIntervalSince(now) / 86400))
        TodayKindBox(kind: task.displayKind, horizontal: 7, vertical: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(task.title).ff(14, bold: true).lineLimit(1).truncationMode(.tail).help(task.title)
                Spacer(minLength: 6)
                Text(StudyTime.dday(deadline, now)).ff(13, bold: true).foregroundStyle(color).fixedSize()
            }
            Text("\(task.effectiveKind) · \(Fmt.monthDayTime.string(from: deadline)) · \(task.overallProgress)%")
                .ff(11)
                .foregroundStyle(Theme.ink(task.effectiveKind))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            dialogs.open(.planHub(taskId: task.id))
        }
        .padding(.bottom, 4)
    }
}

// MARK: - 1.5 Sheet "마감 위험도"

struct TodayRiskSheet: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var ui = TodayUIState.shared
    var viewport: CGSize

    private struct RiskItem: Identifiable {
        var id: String
        var warning: FocusRisk.Warning
    }

    private func effectiveDeadline(_ task: TaskItem) -> Date {
        let cutoff = WorkloadPlan.cutoff(task)
        if let goal = task.goalDeadline, goal < cutoff { return goal }
        return cutoff
    }

    private var risks: [RiskItem] {
        let list = model.riskAssessment()
        let sorted = list.enumerated().sorted { x, y in
            let ba = min(2, max(0, x.element.level - 1))
            let bb = min(2, max(0, y.element.level - 1))
            if ba != bb { return ba > bb }
            let da = effectiveDeadline(x.element.task)
            let db = effectiveDeadline(y.element.task)
            if da != db { return da < db }
            return x.offset < y.offset
        }
        return sorted.map { RiskItem(id: $0.element.task.id + "#\($0.offset)", warning: $0.element) }
    }

    var body: some View {
        let items = risks
        let width = viewport.width - 24
        let capacity = TodayPaging.capacity(width: width, height: viewport.height, reserve: 65, row: 180)
        let page = TodayPaging.clamp(ui.riskPage, items.count, capacity)
        let visible = TodayPaging.slice(items, page, capacity)
        let binding = Binding<Int>(get: { page }, set: { ui.riskPage = $0 })
        VStack(alignment: .leading, spacing: 6) {
            if items.isEmpty {
                Text("현재 감지된 마감 위험이 없어요.").ff(15, bold: true)
            }
            Button("일정 재배치") {
                model.page = .timetable
            }
            .focusButton()
            .padding(.bottom, 4)
            TodayCardGrid(items: visible, columns: TodayPaging.columns(width)) { item in
                TodayRiskCard(risk: item.warning)
            }
            Pager(page: binding, pages: TodayPaging.pages(items.count, capacity), count: items.count)
        }
    }
}

/// Risk card with a live DeadlineCountdownView.
struct TodayRiskCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var risk: FocusRisk.Warning

    var body: some View {
        let task = risk.task
        let cutoff = WorkloadPlan.cutoff(task)
        let ink = Theme.ink(task.effectiveKind)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(task.title).ff(18, bold: true).fixedSize(horizontal: false, vertical: true)
                Text(DisplayRules.riskState(risk.level))
                    .ff(14, bold: true)
                    .foregroundStyle(TodayPalette.key(DisplayRules.riskStateColor(risk.level)))
            }
            .padding(.bottom, 5)
            TodayDeadlineCountdown(due: cutoff)
            Text(Fmt.ymd.string(from: cutoff) + " " + Fmt.time.string(from: cutoff)).ff(13, bold: true)
            Text(risk.message).ff(13).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            lines(task)
            FocusLink("세부계획 확인") {
                dialogs.open(.planHub(taskId: task.id))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.section(task.displayKind))
        .overlay(alignment: .leading) {
            Rectangle().fill(ink).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(ink, lineWidth: 1))
    }

    @ViewBuilder
    private func lines(_ task: TaskItem) -> some View {
        let missing = FocusRisk.hasMissingEstimate(task)
        let remaining = task.remainingEstimatedMinutes
        let own = missing ? (remaining > 0 ? WorkloadPlan.duration(remaining) + " + 미설정" : "미설정") : WorkloadPlan.duration(remaining)
        AddLine(label: "이 일정의 남은 할 일", value: own)
        if let available = risk.available {
            AddLine(label: "마감까지 공부할 수 있는 시간", value: WorkloadPlan.duration(available))
            if let required = risk.required {
                AddLine(label: "마감 전에 해야 할 공부", value: WorkloadPlan.duration(required))
                Battery(level: available > 0 ? min(1, Double(required) / Double(available)) : (required > 0 ? 1 : 0), color: required > available ? Theme.errorInk : Theme.kind(TaskKinds.study), height: 6)
            }
            if let required = risk.required, required > available {
                AddLine(label: "부족한 시간", value: WorkloadPlan.duration(required - available), color: Theme.errorInk)
            }
        }
    }
}

/// DeadlineCountdownView: 14 SemiBold, ticks every second through model.now.
struct TodayDeadlineCountdown: View {
    @EnvironmentObject var model: AppModel
    var due: Date

    var body: some View {
        let text = DeadlineCountdown.format(due, model.now)
        let shown = text.hasPrefix("마감 초과") ? text : "마감까지 " + text
        Text(shown)
            .ff(14, bold: true)
            .monospacedDigit()
    }
}

// MARK: - 7. 오늘 결산 page

enum ReviewPopup: Identifiable {
    case remaining(Int)
    case efficiency
    case subjects

    var id: String {
        switch self {
        case .remaining: return "remaining"
        case .efficiency: return "efficiency"
        case .subjects: return "subjects"
        }
    }
}

struct DayReviewView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared
    @State private var picked: Date?
    @State private var popup: ReviewPopup?

    private var today: Date { model.todayStudyDay }

    private var day: Date {
        let selected = (ui.reviewDate ?? today).startOfDay
        return selected > today ? today : selected
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 8) {
                filterRow
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        ReviewGradeCard(day: day)
                        ReviewFeedbackCard(day: day)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    VStack(alignment: .leading, spacing: 8) {
                        ReviewCostCard(day: day) { budget in
                            popup = .remaining(budget)
                        }
                        HStack(spacing: 6) {
                            Button("예상 / 실제 소요시간") { popup = .efficiency }
                                .focusButton()
                            Button("과목 공부시간") { popup = .subjects }
                                .focusButton()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.bottom, 12)
        }
        .onAppear {
            // Opening the page resets to today's study day (Windows: rail click → _reviewDate = null),
            // unless History asked for a specific day.
            ui.reviewDate = ui.pendingReviewDate
            ui.pendingReviewDate = nil
            picked = day
        }
        .onChange(of: ui.reviewDate) { _, value in
            picked = value ?? today
        }
        .sheet(item: $popup) { item in
            ReviewPopupView(popup: item, day: day)
                .environmentObject(model)
                .environmentObject(dialogs)
        }
    }

    private var filterRow: some View {
        HStack(spacing: 6) {
            Button("‹") { ui.reviewDate = day.addingDays(-1) }.focusButton()
            DateInput(date: pickedBinding)
            Button("›") { ui.reviewDate = min(today, day.addingDays(1)) }.focusButton().disabled(day >= today)
            Button("조회") {
                let chosen = (picked ?? today).startOfDay
                ui.reviewDate = chosen > today ? today : chosen
            }
            .focusButton()
            Button("오늘 공부일") {
                ui.reviewDate = today
                picked = today
            }
            .focusButton()
            Button("History") {
                dialogs.open(.reviewHistory)
            }
            .focusButton()
        }
        .padding(.bottom, 5)
    }

    /// No dates after today's study day (DisplayDateEnd).
    private var pickedBinding: Binding<Date?> {
        Binding<Date?>(get: { picked }, set: { value in
            guard let value else {
                picked = nil
                return
            }
            picked = value.startOfDay > today ? today : value.startOfDay
        })
    }
}

/// "{MM.dd} 공부일 성적표  ·  마감됨|잠정".
struct ReviewGradeCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var day: Date

    var body: some View {
        let today = model.todayStudyDay
        let saved = model.reviewSaved(day)
        let result = model.reviewResult(day)
        let hasData = result.total > 0 || result.actual > 0
        FocusCard("\(Fmt.md.string(from: day)) 공부일 성적표  ·  \(saved != nil ? "마감됨" : "잠정")") {
            if saved != nil && model.canCancelDayClose(day) {
                HStack {
                    Spacer()
                    Button("결산 취소") { cancelClose(today) }
                        .focusButton(.danger)
                }
            }
            scoreLine(result, hasData)
            previous(result, hasData)
            if hasData {
                Battery(level: Double(result.score) / 100, color: Theme.accent, height: 5)
                    .padding(.top, 8)
                    .padding(.bottom, 7)
            }
            ReviewResultLines(result: result)
            notes(result, saved, today)
        }
    }

    private func scoreLine(_ result: FocusDayResult, _ hasData: Bool) -> some View {
        let color: Color = hasData ? (result.score >= 70 ? Theme.successInk : (result.score >= 50 ? Theme.advisoryInk : Theme.errorInk)) : Theme.muted
        return HStack(alignment: .center, spacing: 14) {
            Text(hasData ? FocusMetrics.grade(result.score) : "—")
                .ff(48, bold: true)
                .foregroundStyle(color)
            Text(hasData ? "\(result.score) / 100" : "자료 없음")
                .ff(25, bold: true)
        }
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func previous(_ result: FocusDayResult, _ hasData: Bool) -> some View {
        let before = day.startOfDay.addingDays(-1)
        let prior = model.prefs.dayResults.first { r in
            r.day.startOfDay == before && r.scoreVersion == result.scoreVersion && (r.total > 0 || r.actual > 0)
        }
        if hasData, let prior {
            Text("전일 대비 \(TodayPalette.signed(result.score - prior.score))점")
                .ff(13)
                .foregroundStyle(result.score >= prior.score ? Theme.successInk : Theme.advisoryInk)
        }
    }

    @ViewBuilder
    private func notes(_ result: FocusDayResult, _ saved: FocusDayResult?, _ today: Date) -> some View {
        if result.scoreVersion >= 2 && result.total > 0 && result.done == result.total {
            Text("계획 모두 완료 · S 100점. 소요시간과 점수는 별개입니다.")
                .ff(13, bold: true)
                .foregroundStyle(Theme.successInk)
        }
        if let saved, saved.scoreVersion < 3, day == today {
            Text("이전 방식의 성적표입니다. 결산 취소 후 다시 마감하면 재계산됩니다.")
                .ff(12)
                .foregroundStyle(Theme.advisoryInk)
        }
        if model.checkpointPending {
            Text("마감 또는 되돌리기 저장 복구가 필요한 상태입니다.")
                .ff(13, bold: true)
                .foregroundStyle(Theme.errorInk)
            Button("마감 기록 복구 재시도") {
                let m = model
                m.run({ _ in m.retryDayClose() })
            }
            .focusButton()
        }
        if saved == nil && day == today {
            Button("오늘 공부 마감 · 내일 브리핑") {
                model.beginEndStudy(dialogs)
            }
            .focusButton(.burgundy)
            .padding(.top, 4)
        }
        if let saved, saved.scoreVersion >= 3, StudyJournal.credited(model.tasks, day) != saved.actual {
            Text("확정 성적표는 보존됩니다. 상세 기록에는 수정한 시간이 반영됩니다.")
                .ff(12)
                .foregroundStyle(Theme.advisoryInk)
        }
    }

    private func cancelClose(_ today: Date) {
        let target = day
        let m = model
        m.run({ options in m.undoDayClose(target, options: options) }, onFinish: { result in
            if result.succeeded {
                TodayUIState.shared.reviewDate = target == today ? nil : target
            }
        })
    }
}

/// AddLines of the report card.
struct ReviewResultLines: View {
    var result: FocusDayResult

    var body: some View {
        let rate = result.goal > 0 ? TodayPalette.percent(Double(result.actual) / Double(result.goal)) : "—"
        VStack(spacing: 0) {
            AddLine(label: "목표 공부시간", value: WorkloadPlan.duration(result.goal))
            AddLine(label: result.scoreVersion >= 3 ? "총 공부시간" : "실제 기록 시간 (이전 방식)", value: WorkloadPlan.duration(result.actual))
            AddLine(label: "목표 달성률", value: rate)
            AddLine(label: "계획 완료", value: "\(result.done)/\(result.total)")
            if let ratio = result.completionRatio {
                AddLine(label: "계획 진척", value: TodayPalette.percent(ratio))
            }
            AddLine(label: "미룬 횟수", value: String(result.moved), color: result.moved > 0 ? Theme.errorInk : Theme.ink)
        }
    }
}

/// 피드백 card.
struct ReviewFeedbackCard: View {
    @EnvironmentObject var model: AppModel
    var day: Date

    var body: some View {
        let saved = model.reviewSaved(day)
        let result = model.reviewResult(day)
        let hasData = result.total > 0 || result.actual > 0
        FocusCard("피드백") {
            Text(comment(saved, result, hasData)).ff(16, bold: true).fixedSize(horizontal: false, vertical: true)
            if hasData {
                Text(improvement(result)).ff(13).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func comment(_ saved: FocusDayResult?, _ result: FocusDayResult, _ hasData: Bool) -> String {
        if !model.prefs.coachEnabled { return "공부 피드백이 꺼져 있습니다." }
        if !hasData { return "공부 기록이나 예정 목표가 없습니다." }
        if let saved { return FocusMetrics.displayMessage(saved, model.prefs) }
        let key = Fmt.compactDay.string(from: day) + "-\(result.score)"
        return TodayUIState.shared.coachLine(key, ratio: Double(result.score) / 100)
    }

    private func improvement(_ result: FocusDayResult) -> String {
        if result.moved > 0 { return "개선 목표: 미완료 계획을 실제 가능한 시간에 재배치하세요." }
        if result.score >= 90 { return "개선 목표: 지금의 공부 루틴과 계획된 휴식을 유지하세요." }
        return "개선 목표: 다음 공부에서 가장 중요한 단계 하나를 먼저 끝내세요."
    }
}

/// 시간의 기회비용 card.
struct ReviewCostCard: View {
    @EnvironmentObject var model: AppModel
    var day: Date
    var onRemaining: (Int) -> Void

    var body: some View {
        let today = model.todayStudyDay
        let saved = model.reviewSaved(day)
        let result = model.reviewResult(day)
        let hasData = result.total > 0 || result.actual > 0
        let missing = max(0, result.goal - result.actual)
        FocusCard("시간의 기회비용") {
            Text(hasData ? WorkloadPlan.duration(missing) : "—").ff(32, bold: true)
            if hasData {
                AddLine(label: "목표 대비 공부시간 부족", value: WorkloadPlan.duration(missing))
                AddLine(label: "시급 환산 (가상)", value: wage(saved, result, missing))
            }
            if day == today && hasData {
                FocusLink("남은 공부 · 재계획") {
                    onRemaining(missing)
                }
            }
        }
    }

    private func wage(_ saved: FocusDayResult?, _ result: FocusDayResult, _ missing: Int) -> String {
        if saved != nil && result.hourlyWageAtClose == nil { return "당시 시급 미상" }
        let hourly = result.hourlyWageAtClose ?? model.prefs.hourlyWage
        let won = (Double(missing) * Double(hourly) / 60).rounded()
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let text = formatter.string(from: NSNumber(value: won)) ?? String(Int(won))
        return text + "원"
    }
}

/// 남은 공부 · 재계획 / 예상 / 실제 소요시간 / 과목 공부시간 popups.
struct ReviewPopupView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var popup: ReviewPopup
    var day: Date

    var body: some View {
        switch popup {
        case .remaining(let budget):
            DialogFrame("남은 공부 · 재계획") {
                remaining(budget)
            }
        case .efficiency:
            DialogFrame("예상 / 실제 소요시간") {
                efficiency
            }
        case .subjects:
            DialogFrame("과목 공부시간") {
                subjects
            }
        }
    }

    @ViewBuilder
    private func remaining(_ budget: Int) -> some View {
        let entries = WorkloadPlan.remaining(model.activeTasks).filter { $0.minutes > 0 }
        let ordered = entries.enumerated().sorted { x, y in
            if x.element.date != y.element.date { return x.element.date < y.element.date }
            return x.offset < y.offset
        }.map { $0.element }
        let picked = ReviewPopupView.fit(Array(ordered.prefix(10)), budget)
        ForEach(Array(picked.enumerated()), id: \.offset) { _, entry in
            AddLine(label: entry.title, value: WorkloadPlan.duration(entry.minutes))
        }
        Button("일정 복구") {
            dismiss()
            model.page = .timetable
        }
        .focusButton()
    }

    static func fit(_ entries: [PlanEntry], _ budgetIn: Int) -> [PlanEntry] {
        var budget = budgetIn
        var result: [PlanEntry] = []
        for e in entries {
            if e.minutes > budget { continue }
            result.append(e)
            budget -= e.minutes
        }
        return result
    }

    private var efficiency: some View {
        let comparison = StudyAnalytics.compare(model.reviewCreditGoals(day))
        let delta = comparison.difference
        let label = delta < 0 ? "예상보다 절약" : (delta > 0 ? "예상보다 더 소요" : "예상과 동일")
        return FocusCard("예상시간과 실제 소요시간") {
            AddLine(label: "완료 분량의 원래 예상시간", value: WorkloadPlan.duration(comparison.estimated))
            if comparison.enteredSegments == 0 {
                Text("실제 소요시간을 입력한 공부부터 비교할 수 있어요. 예상시간은 실제 측정값으로 표시하지 않습니다.")
                    .ff(14)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                AddLine(label: "실제 입력한 분량의 예상시간", value: WorkloadPlan.duration(comparison.comparableExpected))
                AddLine(label: "그 분량의 실제 소요시간", value: WorkloadPlan.duration(comparison.comparableActual))
                AddLine(label: label, value: WorkloadPlan.duration(abs(delta)), color: delta <= 0 ? Theme.successInk : Theme.advisoryInk)
                if let ratio = comparison.ratio {
                    AddLine(label: "예상 대비 실제 시간", value: TodayPalette.percent(ratio))
                }
            }
        }
    }

    private var subjects: some View {
        let totals = model.reviewSubjectTotals(day)
        let maxMinutes = Double(max(1, totals.map { $0.minutes }.max() ?? 0))
        return FocusCard("과목 공부시간") {
            ForEach(totals) { item in
                AddLine(label: item.name, value: WorkloadPlan.duration(item.minutes))
                Battery(level: Double(item.minutes) / maxMinutes, color: Theme.accent, height: 5)
                    .padding(.top, 8)
                    .padding(.bottom, 7)
            }
            if totals.isEmpty {
                Text("진척 기록 없음").ff(14).foregroundStyle(Theme.muted)
            }
        }
    }
}

import SwiftUI
import AppKit
import FocusCore

// Shared state and helpers of the 오늘 / 집중 세션 / 오늘 결산 pages (Agent B).
// Windows keeps these in ManagerWindow fields for the window's lifetime.

enum TodaySheetKind: String {
    case goals, important, briefing, risk
}

/// Remembered sub-state (ManagerWindow._todaySheet, _todayPage, _todayImportantPages,
/// _todayRiskPage, _reviewDate, _focusRecordPeriod).
final class TodayUIState: ObservableObject {
    static let shared = TodayUIState()

    @Published var sheet: TodaySheetKind = .goals
    @Published var goalsPage = 0
    @Published var importantPages: [Int] = [0, 0, 0]
    @Published var riskPage = 0
    /// Selected 오늘 결산 day; nil = today's study day.
    @Published var reviewDate: Date?
    @Published var recordPeriod: FocusRecordGroups.Period = .today
    /// Date the review page should show the next time it appears (History click).
    var pendingReviewDate: Date?
    /// The day close was started from the manager: navigate to 오늘 결산 afterwards.
    var navigateAfterClose = false
    /// Coach lines chosen once per key (Windows picks one random line per render).
    private var coachCache: [String: String] = [:]

    func coachLine(_ key: String, ratio: Double) -> String {
        if let cached = coachCache[key] { return cached }
        let line = CoachMessages.choose(ratio)
        coachCache[key] = line
        return line
    }
}

/// Theme keys used by the Windows code ("UrgencyRed", "ErrorInk", …) → colors.
enum TodayPalette {
    static func key(_ k: String) -> Color {
        switch k {
        case "UrgencyRed": return Theme.tone(.red)
        case "UrgencyOrange": return Theme.tone(.orange)
        case "UrgencyGreen": return Theme.tone(.green)
        case "UrgencyBlue": return Theme.tone(.blue)
        case "RiskAmber": return Theme.riskAmber
        case "ErrorInk": return Theme.errorInk
        case "SuccessInk": return Theme.successInk
        case "AdvisoryInk": return Theme.advisoryInk
        case "Muted": return Theme.muted
        case "Accent": return Theme.accent
        case "StudyInk": return Theme.ink(TaskKinds.study)
        case "ExamInk": return Theme.ink(TaskKinds.exam)
        case "AssignmentInk": return Theme.ink(TaskKinds.assignment)
        case "ProjectInk": return Theme.ink(TaskKinds.project)
        case "PriorityCritical": return Color.focus(dark: 0xFF899C, light: 0xB52C37)
        case "PriorityHigh": return Color.focus(dark: 0xE8A19B, light: 0xAD4C45)
        default: return Theme.ink
        }
    }

    /// "#57A97D" → Color.
    static func hex(_ text: String) -> Color {
        let cleaned = text.replacingOccurrences(of: "#", with: "")
        let value = UInt32(cleaned, radix: 16) ?? 0x57A97D
        return Color(nsColor: NSColor(hex: value))
    }

    /// Done background of a today timeline row (TimelineRow).
    static func timelineDoneFill(_ task: TaskItem) -> Color {
        if !task.countsAsStudy { return Theme.blockedFill }
        switch task.effectiveKind {
        case TaskKinds.study: return Theme.blockFill(TaskKinds.study, done: true)
        case TaskKinds.exam: return Theme.blockFill(TaskKinds.exam, done: true)
        case TaskKinds.project: return Theme.blockFill(TaskKinds.project, done: true)
        default: return Theme.blockFill(TaskKinds.assignment, done: true)
        }
    }

    /// CompletedBriefingSurface(displayKind).
    static func briefingDoneFill(_ kind: String) -> Color {
        switch kind {
        case TaskKinds.life: return Theme.blockedFill
        case TaskKinds.assignment: return Theme.blockFill(TaskKinds.assignment, done: true)
        case TaskKinds.exam: return Theme.blockFill(TaskKinds.exam, done: true)
        case TaskKinds.project: return Theme.blockFill(TaskKinds.project, done: true)
        default: return Theme.blockFill(TaskKinds.study, done: true)
        }
    }

    /// .NET "P0".
    static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return "\(Int((value * 100).rounded()))%"
    }

    /// .NET "+0;-0;0".
    static func signed(_ value: Int) -> String {
        if value > 0 { return "+\(value)" }
        if value < 0 { return "\(value)" }
        return "0"
    }
}

/// CompactUi.Capacity / PageCount / ClampPage and ScheduleCardPanel.ColumnsFor.
enum TodayPaging {
    static func columns(_ width: CGFloat) -> Int {
        width >= 670 ? 2 : 1
    }

    static func capacity(width: CGFloat, height: CGFloat, reserve: CGFloat, row: CGFloat, twoColumns: Bool = true) -> Int {
        let cols = twoColumns ? columns(width) : 1
        let h = height > 0 ? height : 620
        let rows = min(4, max(1, Int((max(0, h - reserve) / row).rounded(.down))))
        return cols * rows
    }

    static func pages(_ count: Int, _ capacity: Int) -> Int {
        let c = max(1, capacity)
        return max(1, (count + c - 1) / c)
    }

    static func clamp(_ page: Int, _ count: Int, _ capacity: Int) -> Int {
        min(max(0, page), pages(count, capacity) - 1)
    }

    static func slice<T>(_ items: [T], _ page: Int, _ capacity: Int) -> [T] {
        let c = max(1, capacity)
        let p = clamp(page, items.count, c)
        let start = p * c
        if start >= items.count { return [] }
        let end = min(items.count, start + c)
        return Array(items[start..<end])
    }
}

/// Simple identifiable index for heterogeneous grids.
struct TodayIndex: Identifiable, Hashable {
    let id: Int
}

/// ScheduleCardPanel: N columns, gap 10, rows as tall as their tallest card.
struct TodayCardGrid<Item: Identifiable, Cell: View>: View {
    var items: [Item]
    var columns: Int
    var spacing: CGFloat = 10
    @ViewBuilder var cell: (Item) -> Cell

    private var rows: [[Item]] {
        let n = max(1, columns)
        var result: [[Item]] = []
        var index = 0
        while index < items.count {
            let end = min(items.count, index + n)
            result.append(Array(items[index..<end]))
            index = end
        }
        return result
    }

    var body: some View {
        let n = max(1, columns)
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(row) { item in
                        cell(item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if row.count < n {
                        ForEach(0..<(n - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Ui.CategoryRow with an overridable background and left-border colour.
struct TodayKindBox<Content: View>: View {
    var kind: String
    var fill: Color? = nil
    var border: Color? = nil
    var horizontal: CGFloat = 7
    var vertical: CGFloat = 7
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            content
        }
        .padding(.horizontal, horizontal)
        .padding(.vertical, vertical)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill ?? Theme.section(kind))
        .overlay(alignment: .leading) {
            Rectangle().fill(border ?? Theme.ink(kind)).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

/// Large check box (Windows 15×15 CheckBox, enlarged for the Mac).
struct TodayCheckBox: View {
    var checked: Bool
    var help: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(checked ? Theme.accent : Theme.hoverLine)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Today timeline rows (ManagerDashboard.Today TodayRows)

struct TodayTimelineRow: Identifiable {
    var task: TaskItem
    var step: TaskStep?
    var day: Date
    var official: Bool

    var id: String {
        task.id + "/" + (step?.id ?? "-") + "/" + (official ? "official" : "plan") + "/" + Fmt.compactDay.string(from: day)
    }

    var title: String {
        guard let step else { return task.title }
        return task.title + " · " + step.title
    }

    var done: Bool {
        if task.isCompleted { return true }
        if let step { return step.effectiveProgress == 100 }
        return !official && task.overallProgress == 100
    }

    var progress: Int {
        step?.effectiveProgress ?? task.overallProgress
    }

    var sort: Date {
        if official { return WorkloadPlan.cutoff(task) }
        let start = StudyTime.times(task, step).0 ?? 0
        return day.startOfDay.adding(seconds: start)
    }

    var schedule: String {
        if official {
            let label = task.effectiveKind == TaskKinds.exam ? "시험" : "마감"
            return label + " " + Fmt.monthDayTime.string(from: WorkloadPlan.cutoff(task))
        }
        let slot = StudyTime.times(task, step)
        let range = StudyTime.range(slot.0, slot.1)
        if !range.isEmpty { return range }
        return Fmt.md.string(from: day) + " · 시간 미정"
    }
}

extension AppModel {
    /// TodayRows(now): official rows, plan rows and step rows of today's 06:00 study day.
    func todayTimelineRows(_ now: Date) -> [TodayTimelineRow] {
        var rows: [TodayTimelineRow] = []
        let today = StudyTime.studyDay(now)
        for task in ScheduleArchive.calendarTasks(tasks) {
            let day = WorkloadPlan.defaultDay(task)
            if task.effectiveKind != TaskKinds.study {
                let cutoff = WorkloadPlan.cutoff(task)
                if StudyTime.studyDay(cutoff) == today || (!task.isCompleted && cutoff < now) {
                    rows.append(TodayTimelineRow(task: task, step: nil, day: cutoff.startOfDay, official: true))
                }
            }
            let steps = task.steps
            if steps.isEmpty {
                let eligible = task.effectiveKind == TaskKinds.study || task.plannedDate != nil || task.estimatedMinutes > 0
                if eligible && StudyTime.coversDay(task, nil, day, today) {
                    rows.append(TodayTimelineRow(task: task, step: nil, day: day, official: false))
                }
            } else {
                for step in steps {
                    let date = step.plannedDate ?? day
                    if StudyTime.coversDay(task, step, date, today) {
                        rows.append(TodayTimelineRow(task: task, step: step, day: date, official: false))
                    }
                }
            }
        }
        let ordered = rows.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.done != b.done { return !a.done }
            let sa = a.sort
            let sb = b.sort
            if sa != sb { return sa < sb }
            return x.offset < y.offset
        }
        return ordered.map { $0.element }
    }

    /// StartFocus with the Windows message for refused starts.
    func startFocusReporting(taskId: String?, stepId: String?) {
        let r = startFocus(taskId: taskId, stepId: stepId)
        if !r.succeeded && !r.message.isEmpty {
            notify(r.message)
        }
    }

    /// Toolbar / review "오늘 공부 종료": EndStudy (the shell turns `showDayClose` into the
    /// 오늘 공부 마감 dialog); when the day is already closed, go to 오늘 결산.
    func beginEndStudy(_ dialogs: DialogCenter) {
        if todayClosed {
            TodayUIState.shared.reviewDate = nil
            page = .review
            return
        }
        TodayUIState.shared.navigateAfterClose = true
        run({ options in
            self.endStudy(options: options)
        }, onFinish: { result in
            if !result.succeeded || !self.showDayClose {
                TodayUIState.shared.navigateAfterClose = false
            }
        })
    }

    // MARK: Review data (ManagerDashboard.Analytics BuildReview)

    func reviewSaved(_ day: Date) -> FocusDayResult? {
        prefs.dayResults.first { $0.day.startOfDay == day.startOfDay }
    }

    func reviewResult(_ day: Date) -> FocusDayResult {
        reviewSaved(day) ?? FocusMetrics.result(tasks, prefs, day.startOfDay)
    }

    /// CreditRows(day, 1): goals of `day` whose credited progress rose.
    func reviewCreditGoals(_ day: Date) -> [DailyStudyGoal] {
        var result: [DailyStudyGoal] = []
        for t in tasks where t.countsAsStudy {
            for g in t.dailyGoals where g.day.startOfDay == day.startOfDay {
                let current = g.creditCurrent ?? g.current
                let baseline = g.creditBaseline ?? g.baseline
                if current > baseline { result.append(g) }
            }
        }
        return result
    }

    /// BuildSubjectTotals: subject → credited minutes, sorted descending.
    func reviewSubjectTotals(_ day: Date) -> [SubjectMinutes] {
        var order: [String] = []
        var totals: [String: Int] = [:]
        for t in tasks where t.countsAsStudy {
            for g in t.dailyGoals where g.day.startOfDay == day.startOfDay {
                let current = g.creditCurrent ?? g.current
                let baseline = g.creditBaseline ?? g.baseline
                if current <= baseline { continue }
                let raw = g.creditSubject ?? t.subject
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "미분류" : raw
                if totals[name] == nil { order.append(name) }
                totals[name, default: 0] += g.creditMinutes
            }
        }
        let indices = Array(order.indices)
        let sortedIndices = indices.sorted { a, b in
            let ma = totals[order[a]] ?? 0
            let mb = totals[order[b]] ?? 0
            if ma != mb { return ma > mb }
            return a < b
        }
        return sortedIndices.map { SubjectMinutes(name: order[$0], minutes: totals[order[$0]] ?? 0) }
    }
}

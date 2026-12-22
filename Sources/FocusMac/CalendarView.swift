import SwiftUI
import FocusCore

// Agent D: 월간 시간표 (inv-manager §5, Windows ScheduleCalendar.cs), the widget's
// "학업 일정 달력" modal and the day-detail dialog.

/// Calendar entries sorted like Windows (order, priority descending, title).
@MainActor
private func planningCalendarEntries(_ model: AppModel) -> [ScheduleCalendarData.Entry] {
    let key = "\(Int(Date().timeIntervalSince1970 / 60))"
    return PlanningMemo.shared.value(model, slot: "calendarEntries", key: key) {
        ScheduleCalendarData.entries(model.tasks).enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.order != b.order { return a.order < b.order }
            let ra = TaskPriority.rank(a.task.priority)
            let rb = TaskPriority.rank(b.task.priority)
            if ra != rb { return ra > rb }
            let c = a.title.localizedCompare(b.title)
            if c != .orderedSame { return c == .orderedAscending }
            return x.offset < y.offset
        }.map { $0.element }
    }
}

/// Chip / done-card surface: blocked for non-study tasks, done surface when done and counted.
private func planningCalendarSurface(_ e: ScheduleCalendarData.Entry) -> Color {
    if !e.task.countsAsStudy { return Theme.blockedFill }
    return Theme.blockFill(e.task.effectiveKind, done: e.done)
}

private func planningCalendarInk(_ e: ScheduleCalendarData.Entry) -> Color {
    if e.done { return Theme.muted }
    if !e.task.countsAsStudy { return Theme.blockedInk }
    return Theme.blockInk(e.task.effectiveKind)
}

private func planningMonthStart(_ day: Date) -> Date {
    let d = day.startOfDay
    return d.addingDays(1 - DotNetDate.calendar.component(.day, from: d))
}

// MARK: - Page

struct MonthCalendarView: View {
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        MonthCalendarBody { day in
            dialogs.open(.calendarDay(day: day))
        }
    }
}

// MARK: - Widget modal "학업 일정 달력"

struct MonthCalendarDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var detail: Date? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("학업 일정 달력").ff(17, bold: true)
                Spacer()
                Button {
                    dialogs.close()
                } label: {
                    Image(systemName: "xmark")
                }
                .focusButton(compact: true)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            MonthCalendarBody { day in
                detail = day
            }
            .padding(16)
        }
        .frame(width: 1100, height: 720)
        .background(Theme.canvas)
        .foregroundStyle(Theme.ink)
        .sheet(item: Binding(get: { detail.map { CalendarDetailDay(day: $0) } }, set: { detail = $0?.day })) { item in
            CalendarDayDialog(day: item.day)
                .environmentObject(model)
                .environmentObject(dialogs)
        }
    }
}

private struct CalendarDetailDay: Identifiable {
    var day: Date
    var id: TimeInterval { day.timeIntervalSince1970 }
}

// MARK: - Shared month renderer

struct MonthCalendarBody: View {
    var onDay: (Date) -> Void
    @EnvironmentObject var model: AppModel
    @ObservedObject private var state = PlanningUIState.shared

    init(onDay: @escaping (Date) -> Void) {
        self.onDay = onDay
    }

    private var month: Date { planningMonthStart(state.calendarSelected) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navigation
                .padding(.bottom, 8)
            legend
                .padding(.bottom, 10)
            GeometryReader { geo in
                grid(geo.size.height)
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 5) {
            Text(Fmt.yearMonth.string(from: month)).ff(23, bold: true).foregroundStyle(Theme.ink)
            Spacer()
            Button("‹ 이전 달") {
                state.calendarSelected = DotNetDate.calendar.date(byAdding: .month, value: -1, to: month) ?? month
            }
            .focusButton()
            Button("오늘") {
                state.calendarSelected = Date().startOfDay
            }
            .focusButton()
            Button("다음 달 ›") {
                state.calendarSelected = DotNetDate.calendar.date(byAdding: .month, value: 1, to: month) ?? month
            }
            .focusButton()
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            Text("● 시험 · 세부계획").ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.exam))
            Text("● 과제 · 세부계획").ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.assignment))
            Text("● 프로젝트").ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.project))
            Text("● 해야 할 일").ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.study))
            Spacer()
            PlanningCheck("완료 포함", isOn: $state.calendarIncludeDone)
        }
    }

    private var weeks: Int {
        let offset = (month.dotNetWeekday + 6) % 7
        let days = DotNetDate.calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return (offset + days + 6) / 7
    }

    private func grid(_ height: CGFloat) -> some View {
        let weekCount = weeks
        let offset = (month.dotNetWeekday + 6) % 7
        let first = month.addingDays(-offset)
        let last = first.addingDays(weekCount * 7)
        let includeDone = state.calendarIncludeDone
        let raw = (max(0, height - 23) / CGFloat(max(1, weekCount)) - 24) / 18
        let preview = min(3, max(0, Int(raw.rounded(.down))))
        var byDay: [Date: [ScheduleCalendarData.Entry]] = [:]
        for e in planningCalendarEntries(model) where e.day >= first && e.day < last && (includeDone || !e.done) {
            byDay[e.day, default: []].append(e)
        }
        let names = ["월", "화", "수", "목", "금", "토", "일"]
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { c in
                    Text(names[c])
                        .ff(13, bold: true)
                        .foregroundStyle(c == 6 ? Theme.errorInk : Theme.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 23, alignment: .top)
            ForEach(0..<weekCount, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        let day = first.addingDays(r * 7 + c)
                        MonthDayCell(day: day, month: month, items: byDay[day] ?? [], preview: preview,
                                     selected: day == state.calendarSelected.startOfDay) {
                            state.calendarSelected = day
                            onDay(day)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

private struct MonthDayCell: View {
    var day: Date
    var month: Date
    var items: [ScheduleCalendarData.Entry]
    var preview: Int
    var selected: Bool
    var action: () -> Void
    @EnvironmentObject var model: AppModel

    var body: some View {
        let sameMonth = planningMonthStart(day) == month
        let isToday = day == Date().startOfDay
        let background = selected ? Theme.selected : sameMonth ? Theme.cardFill : Theme.field
        Button(action: action) {
            cellContent(sameMonth: sameMonth, isToday: isToday)
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(background, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous).strokeBorder(selected ? Theme.accent : MacAppearance.quietBorder, lineWidth: selected ? 1.75 : 0.75).allowsHitTesting(false))
                .clipShape(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(1)
        .help("\(Fmt.md.string(from: day)) · \(items.count)개")
    }

    private func cellContent(sameMonth: Bool, isToday: Bool) -> some View {
        let events = eventNames
        let official = items.filter { $0.order == 0 && $0.task.effectiveKind != TaskKinds.life }
        let ordered = official + items.filter { !($0.order == 0 && $0.task.effectiveKind != TaskKinds.life) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("\(DotNetDate.calendar.component(.day, from: day))" + (isToday ? " 오늘" : ""))
                    .ff(13, bold: true)
                    .foregroundStyle(isToday ? Theme.successInk : sameMonth ? Theme.ink : Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if official.count > 0 { Text("마감 \(official.count)").ff(10, bold: true).foregroundStyle(Theme.errorInk) }
                if items.count > preview {
                    Text("+\(items.count - preview)").ff(10, bold: true).foregroundStyle(Theme.muted)
                }
            }
            .padding(.bottom, 2)
            if let first = events.first {
                Text(first + (events.count > 1 ? " +\(events.count - 1)" : ""))
                    .ff(11, bold: true)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(events.joined(separator: " · "))
            }
            ForEach(0..<min(preview, items.count), id: \.self) { i in
                chip(ordered[i])
            }
        }
    }

    private var eventNames: [String] {
        let prefs = model.prefs
        let events = prefs.academicEvents.filter { $0.covers(day) }.map { $0.title }
        let vacations = prefs.academicPeriods.filter { $0.vacation && $0.covers(day) }.map { $0.title }
        return events + vacations
    }

    private func chip(_ e: ScheduleCalendarData.Entry) -> some View {
        Text((e.done ? "✓ " : "") + e.label + " · " + e.title)
            .ff(11)
            .foregroundStyle(planningCalendarInk(e))
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 17)
            .background(planningCalendarSurface(e), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .padding(.bottom, 1)
            .help(e.label + " · " + e.title)
    }
}

// MARK: - Day dialog ("M월 d일 dddd", width 540)

struct CalendarDayDialog: View {
    let day: Date
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared

    init(day: Date) {
        self.day = day
    }

    var body: some View {
        DialogFrame(Fmt.widgetDate.string(from: day), width: 540) {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        let d = day.startOfDay
        let prefs = model.prefs
        let total = WorkloadPlan.calendarMinutesOn(model.activeTasks, d)
        let capacity = StudyAvailability.calendarAvailableMinutes(prefs.effectiveBlocks, d, Date())
        let includeDone = state.calendarIncludeDone
        let entries = planningCalendarEntries(model).filter { $0.day == d && (includeDone || !$0.done) }
        ForEach(prefs.academicPeriods.filter { $0.covers(d) }) { period in
            Text(period.title).ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.study))
        }
        ForEach(prefs.academicEvents.filter { $0.covers(d) && !$0.blockStudy }) { event in
            Text(event.title + " · 일정 정보").ff(13).foregroundStyle(Theme.muted)
        }
        Text("남은 공부 \(WorkloadPlan.duration(total)) · 공부 가능 \(WorkloadPlan.duration(capacity))")
            .ff(14, bold: true)
            .foregroundStyle(total > capacity ? Theme.errorInk : Theme.ink)
        if entries.isEmpty {
            Text("등록된 일정이 없어요.").ff(13).foregroundStyle(Theme.muted)
        }
        ForEach(0..<entries.count, id: \.self) { i in
            entryCard(entries[i])
                .padding(.top, 5)
        }
        let slices = StudyAvailability.slices(prefs.effectiveBlocks, d)
        ForEach(0..<slices.count, id: \.self) { i in
            Text("\(StudyAvailability.clock(slices[i].start))–\(StudyAvailability.clock(slices[i].end))  \(slices[i].title)")
                .ff(12)
                .foregroundStyle(Theme.muted)
        }
    }

    private func entryCard(_ e: ScheduleCalendarData.Entry) -> some View {
        let kind = e.task.displayKind
        let postponed = e.isPlan ? PostponementLog.count(e.task, e.step?.id) : PostponementLog.total(e.task)
        let fill = e.done ? planningCalendarSurface(e) : Theme.section(kind)
        let edge = e.done ? Theme.line : Theme.ink(kind)
        return PlanningKindRow(fill: fill, edge: edge, padding: 10) {
            Text((e.done ? "✓ " : "") + e.label + (e.task.archived ? " · 보관됨" : ""))
                .ff(12, bold: true)
                .foregroundStyle(e.done ? Theme.muted : PlanningInk.color(e.color))
            Text(e.title).ff(15, bold: true).foregroundStyle(Theme.ink)
            Text(e.details).ff(12).foregroundStyle(Theme.muted)
            if postponed > 0 && e.order != 3 {
                Text(PostponementLog.badge(postponed)).ff(13, bold: true).foregroundStyle(Theme.errorInk)
            }
            if e.order != 3 && !e.task.archived {
                FocusLink(e.isPlan ? "진행률 / 날짜" : "상세 보기") {
                    if e.isPlan {
                        dialogs.open(.progress(taskId: e.task.id, stepId: e.step?.id))
                    } else {
                        dialogs.open(.details(request: EditRequest(task: e.task, isNew: false), focusPlans: false))
                    }
                }
                .disabled(e.isPlan && e.task.isCompleted)
            }
        }
    }
}

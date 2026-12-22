import SwiftUI
import AppKit
import FocusCore

// Agent D: 주간 시간표 (inv-manager §4, Windows TimetableView.cs) plus the
// "MM.dd 마감 일정" and "시각 미정 공부" dialogs.

private let timetableGutter: CGFloat = 54
private let timetableSpace = "timetableCanvas"

/// Everything the week grid needs, computed once per data version / options.
struct TimetableData {
    var week: Date
    var boundary: Int
    var axis: TimetableAxis
    var slots: [CalendarSlot]
    var segments: [TimetableGeometry.Segment]
    var conflicts: Set<String>
    var tasks: [String: TaskItem]
    var loads: [Int]
    var loadInks: [String]
    var contexts: [[String]]
    var deadlines: [[TaskItem]]
    var pendingUntimed: [PlanEntry]
    var finishedUntimed: [ScheduleCalendarData.Entry]

    var untimedCount: Int { pendingUntimed.count + finishedUntimed.count }

    @MainActor
    static func build(_ model: AppModel, week: Date, boundary: Int, filter: String, includeDone: Bool) -> TimetableData {
        let calendarTasks = ScheduleArchive.calendarTasks(model.tasks)
        var byId: [String: TaskItem] = [:]
        for t in calendarTasks where byId[t.id] == nil {
            byId[t.id] = t
        }
        var dailyLoads: [Date: Int] = [:]
        for e in WorkloadPlan.remaining(model.activeTasks) {
            dailyLoads[e.date, default: 0] += e.minutes
        }
        let reserved = ScheduleConflicts.slots(model.activeTasks).filter { $0.official || $0.kind == TaskKinds.life }
        var loads: [Int] = []
        var inks: [String] = []
        var contexts: [[String]] = []
        var deadlines: [[TaskItem]] = []
        let prefs = model.prefs
        for i in 0..<7 {
            let date = week.addingDays(i)
            let load = dailyLoads[date] ?? 0
            loads.append(load)
            inks.append(StudyCapacity.loadInk(prefs, date, load, reserved))
            let events = prefs.academicEvents.filter { $0.covers(date) && !$0.blockStudy }.map { $0.title }
            let vacations = prefs.academicPeriods.filter { $0.vacation && $0.covers(date) }.map { $0.title }
            contexts.append(events + vacations)
            let due = calendarTasks.filter { t in
                (TaskKinds.deadlineOnly(t.effectiveKind) || t.effectiveKind == TaskKinds.exam)
                    && TimetableGeometry.displayDay(t.effectiveKind == TaskKinds.exam ? (t.startTime ?? t.deadline) : t.deadline, boundary) == date && (includeDone || !t.isCompleted)
            }
            deadlines.append(due.sorted { $0.deadline < $1.deadline })
        }
        let first = TimetableGeometry.start(week, 0, boundary)
        let last = first.addingDays(7)
        var slots = ScheduleConflicts.slots(calendarTasks, includeCompleted: includeDone, calendarHistory: true).filter { s in
            (filter == "전체" || filter == s.kind || s.kind == "불가") && s.start < last && s.end > first
        }
        for block in AvailabilityOccurrences.forTimetable(prefs.effectiveBlocks, first, last) {
            let key = "blocked:\(block.title):\(block.start.timeIntervalSince1970):\(block.end.timeIntervalSince1970)"
            slots.append(CalendarSlot(key: key, taskId: "", stepId: nil, title: block.title, kind: "불가", start: block.start, end: block.end, fixed: true))
        }
        var conflicts = Set<String>()
        for c in ScheduleConflicts.find(model.activeTasks, prefs.effectiveBlocks) {
            conflicts.insert(c.left.key)
            conflicts.insert(c.right.key)
        }
        let sleep = AvailabilityOccurrences.forTimetable(prefs.effectiveBlocks.filter(\.isSleep), first, last)
        let otherBlocks = AvailabilityOccurrences.between(prefs.effectiveBlocks.filter { !$0.isSleep }, first, last)
        let compressed = Set((0..<24).filter { hour in
            (0..<7).allSatisfy { d in
                let a = TimetableGeometry.start(week, d, boundary).addingHours(Double(hour))
                let z = a.addingHours(1)
                return sleep.contains { $0.start <= a && $0.end >= z }
                    && !otherBlocks.contains { $0.start < z && $0.end > a }
                    && !slots.contains { $0.kind != "불가" && $0.start < z && $0.end > a }
            }
        })
        let axis = TimetableAxis(compressed: compressed)
        let intervals = slots.map { s -> (Date, Date) in (s.start, s.end) }
        let segments = TimetableGeometry.layout(intervals, week, boundary)
        let weekEnd = week.addingDays(7)
        let pending = WorkloadPlan.remaining(model.activeTasks, calendar: true).filter { e in
            guard let parent = e.parentTask else { return false }
            return e.slotStart == nil && e.date >= week && e.date < weekEnd && (filter == "전체" || parent.effectiveKind == filter)
        }
        var finished: [ScheduleCalendarData.Entry] = []
        if includeDone {
            finished = ScheduleCalendarData.entries(calendarTasks).filter { e in
                guard e.isPlan && e.done && e.day >= week && e.day < weekEnd else { return false }
                guard filter == "전체" || e.task.effectiveKind == filter else { return false }
                let times = StudyTime.times(e.task, e.step)
                guard let a = times.0, let b = times.1 else { return true }
                return StudyTime.duration(a, b) == nil
            }
        }
        return TimetableData(week: week, boundary: boundary, axis: axis, slots: slots, segments: segments, conflicts: conflicts, tasks: byId,
                             loads: loads, loadInks: inks, contexts: contexts, deadlines: deadlines,
                             pendingUntimed: pending, finishedUntimed: finished)
    }
}

/// Live drag state (ghost + status line).
private struct TimetableDrag: Equatable {
    var key: String
    var ghost: CGRect?
}

/// Pending drop waiting for the "시간표 변경" confirmation.
private struct TimetableDrop {
    var edits: [ScheduleBatch.Edit]
    var expected: [String: String]
    var message: String
}

// MARK: - Page

struct TimetableView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared
    @State private var wake: Int? = nil
    @State private var status = ""
    @State private var drag: TimetableDrag? = nil
    @State private var drop: TimetableDrop? = nil

    private var boundary: Int {
        min(1439, max(0, model.prefs.timetableStartMinute))
    }

    private var week: Date {
        state.timetableWeek ?? TimetableGeometry.monday(TimetableGeometry.displayDay(Date(), boundary))
    }

    private var filterLabel: Binding<String> {
        Binding(get: {
            state.timetableFilter == "전체" ? "전체" : TaskKinds.display(state.timetableFilter)
        }, set: { value in
            state.timetableFilter = value == "공부" ? TaskKinds.study : value
        })
    }

    private func data() -> TimetableData {
        let w = week
        let b = boundary
        let f = state.timetableFilter
        let d = state.timetableIncludeDone
        let key = "\(w.timeIntervalSince1970)|\(b)|\(f)|\(d)|\(Int(Date().timeIntervalSince1970 / 60))"
        return PlanningMemo.shared.value(model, slot: "timetable", key: key) {
            TimetableData.build(model, week: w, boundary: b, filter: f, includeDone: d)
        }
    }

    var body: some View {
        let info = data()
        VStack(alignment: .leading, spacing: 0) {
            Text("일정을 끌어 이동하고, 아래쪽을 당겨 시간을 조절하세요.").ff(12).foregroundStyle(Theme.muted)
                .padding(.bottom, 4)
            controls(info)
            legend
            Text(status.isEmpty ? " " : status).ff(13).foregroundStyle(Theme.muted)
                .padding(.bottom, 4)
            GeometryReader { geo in
                grid(info, geo.size)
            }
        }
        .onAppear {
            if wake == nil {
                wake = boundary
            }
        }
        .alert("시간표 변경", isPresented: Binding(get: { drop != nil }, set: { if !$0 { drop = nil } }), presenting: drop) { d in
            Button("예") { apply(d) }
            Button("아니요", role: .cancel) { status = "변경 취소" }
        } message: { d in
            Text(d.message)
        }
    }

    // MARK: Top area

    private func controls(_ info: TimetableData) -> some View {
        PlanningFlow(spacing: 5, lineSpacing: 5) {
            Button("‹ 이전 주") { changeWeek(week.addingDays(-7)) }
                .focusButton()
            Button("이번 주") { changeWeek(TimetableGeometry.monday(TimetableGeometry.displayDay(Date(), boundary))) }
                .focusButton()
            Button("다음 주 ›") { changeWeek(week.addingDays(7)) }
                .focusButton()
            Text("\(Fmt.md.string(from: week)) – \(Fmt.md.string(from: week.addingDays(6)))")
                .ff(17, bold: true)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 5)
            TimeInput(minutes: $wake)
                .padding(.leading, 7)
            Button("기상 시각 적용", action: applyWake)
                .focusButton()
            PlanningChoice(options: ["전체"] + TaskKinds.displayOrder.map { TaskKinds.display($0) }, selection: filterLabel, width: 115)
            PlanningCheck("완료 포함", isOn: $state.timetableIncludeDone)
                .padding(.horizontal, 4)
            Button("실행 취소") {
                _ = model.undoLast()
            }
            .focusButton()
            .disabled(!model.canUndo)
            if info.untimedCount > 0 {
                Button("시각 미정 \(info.untimedCount)개") { dialogs.open(.untimed(weekStart: week)) }
                    .focusButton()
            }
        }
    }

    private var legend: some View {
        PlanningFlow(spacing: 13, lineSpacing: 4) {
            legendItem("불가", "공부 불가 시간")
            legendItem(TaskKinds.study, "해야 할 일")
            legendItem(TaskKinds.assignment, "과제 세부계획")
            legendItem(TaskKinds.exam, "시험 · 시험 세부계획")
            legendItem(TaskKinds.project, "프로젝트 세부계획")
        }
        .padding(.top, 7)
        .padding(.bottom, 5)
    }

    private func legendItem(_ kind: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(TimetablePalette.surface(kind, done: false))
                .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(TimetablePalette.border(kind), lineWidth: 1))
                .frame(width: 13, height: 13)
            Text(label).ff(12).foregroundStyle(Theme.ink)
        }
    }

    private func changeWeek(_ next: Date) {
        state.timetableWeek = next
    }

    private func applyWake() {
        guard let v = wake else {
            status = "HH:mm으로 입력하세요."
            return
        }
        let old = model.prefs.timetableStartMinute
        model.prefs.timetableStartMinute = v
        if let error = model.savePrefsQuietly() {
            model.prefs.timetableStartMinute = old
            status = error
            return
        }
        status = ""
    }

    // MARK: Grid

    private func headerHeight(_ info: TimetableData) -> CGFloat {
        var h: CGFloat = 8 + 19 + 17
        if info.contexts.contains(where: { !$0.isEmpty }) { h += 15 }
        if info.deadlines.contains(where: { !$0.isEmpty }) { h += 15 }
        if info.deadlines.contains(where: { $0.count > 1 }) { h += 20 }
        return h
    }

    @ViewBuilder
    private func grid(_ info: TimetableData, _ size: CGSize) -> some View {
        let dayWidth = max(65, (size.width - timetableGutter - 16) / 7)
        let header = headerHeight(info)
        let hourHeight = min(42, max(18, (size.height - header - 6) / CGFloat(info.axis.length / 60)))
        let width = timetableGutter + 7 * dayWidth
        let height = CGFloat(info.axis.length / 60) * hourHeight
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 0) {
                dayHeader(info, dayWidth: dayWidth)
                    .frame(width: width, height: header, alignment: .topLeading)
                canvas(info, dayWidth: dayWidth, hourHeight: hourHeight, width: width, height: height)
            }
        }
    }

    private func dayHeader(_ info: TimetableData, dayWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: timetableGutter, height: 1)
            ForEach(0..<7, id: \.self) { i in
                TimetableDayHeader(info: info, index: i)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 4)
                    .frame(width: dayWidth, alignment: .topLeading)
            }
        }
    }

    private func canvas(_ info: TimetableData, dayWidth: CGFloat, hourHeight: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let unit = hourHeight / 60
        return ZStack(alignment: .topLeading) {
            Theme.field
            TimetableLines(boundary: info.boundary, axis: info.axis, dayWidth: dayWidth, hourHeight: hourHeight)
            ForEach(0..<info.segments.count, id: \.self) { i in
                tile(info, i, dayWidth: dayWidth, unit: unit, width: width, height: height)
            }
            if let ghost = drag?.ghost {
                Rectangle()
                    .fill(Theme.selected)
                    .overlay(Rectangle().strokeBorder(Theme.accent, lineWidth: 2))
                    .opacity(0.65)
                    .frame(width: ghost.width, height: ghost.height)
                    .offset(x: ghost.minX, y: ghost.minY)
                    .allowsHitTesting(false)
            }
            nowLine(info, dayWidth: dayWidth, unit: unit)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipped()
        .coordinateSpace(name: timetableSpace)
    }

    @ViewBuilder
    private func nowLine(_ info: TimetableData, dayWidth: CGFloat, unit: CGFloat) -> some View {
        let now = model.now
        let current = info.week.daysUntil(TimetableGeometry.displayDay(now, info.boundary))
        if current >= 0 && current < 7 {
            let start = TimetableGeometry.start(info.week, current, info.boundary)
            let y = CGFloat(info.axis.position(now.timeIntervalSince(start) / 60)) * unit
            Rectangle()
                .fill(Theme.errorInk)
                .frame(width: dayWidth, height: 2)
                .offset(x: timetableGutter + CGFloat(current) * dayWidth, y: y - 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func tile(_ info: TimetableData, _ i: Int, dayWidth: CGFloat, unit: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let part = info.segments[i]
        if part.index < info.slots.count {
            let slot = info.slots[part.index]
            let lanes = CGFloat(max(1, part.lanes))
            let x = timetableGutter + CGFloat(part.day) * dayWidth + CGFloat(part.lane) * dayWidth / lanes + 2
            let y = CGFloat(info.axis.position(part.start)) * unit
            let w = max(1, dayWidth / lanes - 4)
            let h = max(1, CGFloat(info.axis.position(part.end) - info.axis.position(part.start)) * unit - 1)
            let task = info.tasks[slot.taskId]
            let step = task?.step(slot.stepId)
            TimetableTile(
                slot: slot,
                part: part,
                task: task,
                step: step,
                rect: CGRect(x: x, y: y, width: w, height: h),
                conflict: info.conflicts.contains(slot.key),
                week: info.week,
                boundary: info.boundary,
                axis: info.axis,
                dayWidth: dayWidth,
                unit: unit,
                canvasSize: CGSize(width: width, height: height),
                dragKey: drag?.key,
                onDrag: { key, ghost, text in
                    drag = TimetableDrag(key: key, ghost: ghost)
                    status = text
                },
                onDrop: { target in
                    drag = nil
                    if let target, let t = task {
                        applySlot(t, step, target.start, target.end)
                    }
                }
            )
            .id(slot.key + "#\(part.day)")
        }
    }

    // MARK: Apply

    private func applySlot(_ task: TaskItem, _ step: TaskStep?, _ start: Date, _ end: Date) {
        let edits = [ScheduleBatch.Edit(target: ScheduleBatch.Selection(taskId: task.id, stepId: step?.id), shiftDays: 0, fixed: nil, priority: nil, newStart: start, newEnd: end)]
        let built = model.buildScheduleBatch(edits)
        guard let preview = built.preview, let first = preview.changes.first else {
            status = built.message
            return
        }
        let expected = model.batchSignatures(preview)
        // Windows 1.6.4: a drag applies at once; ⌘⌥Z (↶ in the header) undoes it.
        let summary = first.describe()
        model.run({ options in
            model.applyScheduleBatch(edits, expected: expected, options: options)
        }, onFinish: { result in
            status = result.succeeded ? summary + " · 되돌리려면 ↶ (⌘⌥Z)" : result.message
        })
    }

    private func apply(_ d: TimetableDrop) {
        model.run({ options in
            model.applyScheduleBatch(d.edits, expected: d.expected, options: options)
        }, onFinish: { result in
            status = result.message
        })
    }
}

// MARK: - Day header

private struct TimetableDayHeader: View {
    var info: TimetableData
    var index: Int
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        let date = info.week.addingDays(index)
        let today = TimetableGeometry.displayDay(Date(), info.boundary) == date
        let context = info.contexts[index]
        let due = info.deadlines[index]
        VStack(alignment: .leading, spacing: 1) {
            Text(Fmt.mdWeekday.string(from: date))
                .ff(14, bold: true)
                .foregroundStyle(today ? Theme.successInk : Theme.ink)
                .lineLimit(1)
            Text(WorkloadPlan.duration(info.loads[index]) + " / " + WorkloadPlan.duration(model.prefs.goalFor(date)))
                .ff(12, bold: true)
                .foregroundStyle(PlanningInk.color(info.loadInks[index]))
                .lineLimit(1)
            if let first = context.first {
                Text(first + (context.count > 1 ? " +\(context.count - 1)" : ""))
                    .ff(11)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(context.joined(separator: " · "))
            }
            if let task = due.first {
                deadlineLine(task)
            }
            if due.count > 1 {
                FocusLink("+\(due.count - 1)개") {
                    dialogs.open(.dayDeadlines(day: date))
                }
            }
        }
    }

    private func deadlineLine(_ task: TaskItem) -> some View {
        let prefix = task.isCompleted ? "✓ " : ""
        let label = TaskKinds.deadlineLabel(task.effectiveKind)
        let tip = "\(task.title) · 공식 \(label) \(Fmt.monthDayTime.string(from: task.deadline))" + (task.archived ? " · 보관됨" : "")
        return Text("\(prefix)\(label) \(Fmt.time.string(from: task.effectiveKind == TaskKinds.exam ? (task.startTime ?? task.deadline) : task.deadline)) \(task.title)")
            .ff(11, bold: true)
            .foregroundStyle(task.isCompleted ? Theme.muted : Theme.ink(task.effectiveKind))
            .lineLimit(1)
            .truncationMode(.tail)
            .help(tip)
            .onTapGesture {
                if !task.archived {
                    dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                }
            }
    }
}

// MARK: - Hour/day lines and hour labels

private struct TimetableLines: View {
    var boundary: Int
    var axis: TimetableAxis
    var dayWidth: CGFloat
    var hourHeight: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                var path = Path()
                for i in 0...24 {
                    let y = CGFloat(axis.position(Double(i * 60)) / 60) * hourHeight
                    path.move(to: CGPoint(x: timetableGutter, y: y + 0.5))
                    path.addLine(to: CGPoint(x: size.width, y: y + 0.5))
                }
                for i in 0...7 {
                    let x = timetableGutter + CGFloat(i) * dayWidth
                    path.move(to: CGPoint(x: x + 0.5, y: 0))
                    path.addLine(to: CGPoint(x: x + 0.5, y: size.height))
                }
                context.stroke(path, with: .color(Theme.line), lineWidth: 1)
            }
            ForEach(0..<24, id: \.self) { i in
                Text(axis.compressed.contains(i) ? "·" : label(i))
                    .ff(11)
                    .foregroundStyle(Theme.muted)
                    .offset(x: 4, y: CGFloat(axis.position(Double(i * 60)) / 60) * hourHeight + 2)
            }
        }
        .allowsHitTesting(false)
    }

    private func label(_ i: Int) -> String {
        let minute = boundary + i * 60
        return String(format: "%02d:%02d", (minute % 1440) / 60, minute % 60)
    }
}

// MARK: - Tile

private struct TimetableTile: View {
    var slot: CalendarSlot
    var part: TimetableGeometry.Segment
    var task: TaskItem?
    var step: TaskStep?
    var rect: CGRect
    var conflict: Bool
    var week: Date
    var boundary: Int
    var axis: TimetableAxis
    var dayWidth: CGFloat
    var unit: CGFloat
    var canvasSize: CGSize
    var dragKey: String?
    var onDrag: (String, CGRect?, String) -> Void
    var onDrop: ((start: Date, end: Date)?) -> Void
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    private var interactive: Bool {
        guard let task else { return false }
        return !task.archived && slot.kind != "불가"
    }

    private var editable: Bool {
        guard let task, interactive else { return false }
        return !slot.completed && !slot.fixed && !slot.official && !model.isFocusLocked(task)
    }

    private var dayStart: Date {
        TimetableGeometry.start(week, part.day, boundary)
    }

    /// Only the piece containing the real end can be resized.
    private var containsEnd: Bool {
        let endMinutes = slot.end.timeIntervalSince(dayStart) / 60
        return part.end >= min(1440, endMinutes) && slot.end <= dayStart.addingDays(1)
    }

    private var tooltip: String {
        var text = slot.title + "\n" + Fmt.monthDayTime.string(from: slot.start) + " – " + Fmt.monthDayTime.string(from: slot.end)
        if slot.fixed { text += "\n고정 일정" }
        if conflict { text += "\n시간 겹침" }
        return text
    }

    var body: some View {
        base
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .opacity(dragKey == slot.key ? 0.85 : 1)
    }

    @ViewBuilder
    private var base: some View {
        if !interactive {
            content
                .help(tooltip)
        } else if editable {
            content
                .help(tooltip)
                .contextMenu { menu }
                .onTapGesture(count: 2) { openProgress() }
                .gesture(dragGesture)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        if rect.height >= 12 && p.y >= rect.height - 6 && containsEnd {
                            NSCursor.resizeUpDown.set()
                        } else {
                            NSCursor.openHand.set()
                        }
                    case .ended:
                        NSCursor.arrow.set()
                    }
                }
        } else {
            content
                .help(tooltip)
                .contextMenu { menu }
                .onTapGesture { openDetails() }
        }
    }

    private var content: some View {
        let size = CGFloat(TimetableTextSize.forTile(width: Double(rect.width), height: Double(rect.height), titleLength: slot.title.count))
        let ink = slot.completed ? Theme.muted : TimetablePalette.ink(slot.kind)
        let border = slot.completed ? Theme.line : conflict ? Theme.errorInk : TimetablePalette.border(slot.kind)
        let nextDay = slot.end.startOfDay > slot.start.startOfDay
        let time = Fmt.time.string(from: slot.start) + "–" + Fmt.time.string(from: slot.end) + (nextDay ? " (+1)" : "") + (slot.fixed ? " · 고정" : "")
        return VStack(spacing: 0) {
            Text((slot.completed ? "✓ " : "") + slot.title)
                .font(FocusFont.font(size, bold: true))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .truncationMode(.tail)
            if rect.height >= max(30, size * 3.5) {
                Text(time)
                    .font(FocusFont.font(min(10, size)))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
        .frame(width: rect.width, height: rect.height)
        .background {
            // Windows 1.6.3: unavailable time is neutral gray with stripes, never a kind color.
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(TimetablePalette.surface(slot.kind, done: slot.completed))
                if slot.kind == "불가" {
                    MacHatch(color: Theme.blockedStroke.opacity(0.45))
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(border, lineWidth: 0.85).allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var menu: some View {
        Button("상세 편집") { openDetails() }
        if !slot.official && !slot.completed {
            Button("진행률·시간 수정") { openProgress() }
        }
    }

    private func openDetails() {
        guard let task else { return }
        dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: step != nil))
    }

    private func openProgress() {
        guard let task else { return }
        dialogs.open(.progress(taskId: task.id, stepId: step?.id))
    }

    private func isResize(_ start: CGPoint) -> Bool {
        rect.height >= 12 && start.y >= rect.maxY - 6 && containsEnd
    }

    private func candidate(_ p: CGPoint, press: CGPoint, resize: Bool) -> (start: Date, end: Date) {
        let column = min(6, max(0, Int(((p.x - timetableGutter) / dayWidth).rounded(.down))))
        let dayDelta = column - part.day
        return TimetableGeometry.move(slot.start, slot.end, dayDelta: dayDelta, minuteDelta: axis.minute(Double(p.y / unit)) - axis.minute(Double(press.y / unit)), resize: resize)
    }

    private func ghostRect(_ target: (start: Date, end: Date)) -> CGRect? {
        guard let piece = TimetableGeometry.layout([(target.start, target.end)], week, boundary).first else { return nil }
        let x = timetableGutter + CGFloat(piece.day) * dayWidth + 2
        let y = CGFloat(axis.position(piece.start)) * unit
        let h = max(2, CGFloat(axis.position(piece.end) - axis.position(piece.start)) * unit)
        return CGRect(x: x, y: y, width: dayWidth - 4, height: h)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(timetableSpace))
            .onChanged { value in
                let resize = isResize(value.startLocation)
                let target = candidate(value.location, press: value.startLocation, resize: resize)
                let text = "\(slot.title) → \(Fmt.monthDayTime.string(from: target.start))–\(Fmt.monthDayTime.string(from: target.end))"
                onDrag(slot.key, ghostRect(target), text)
            }
            .onEnded { value in
                let p = value.location
                let inside = p.x >= timetableGutter && p.x <= canvasSize.width && p.y >= 0 && p.y <= canvasSize.height
                if !inside {
                    onDrop(nil)
                    return
                }
                let resize = isResize(value.startLocation)
                onDrop(candidate(p, press: value.startLocation, resize: resize))
            }
    }
}

// MARK: - "MM.dd 마감 일정" (+N개)

struct DayDeadlinesDialog: View {
    let day: Date
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared

    init(day: Date) {
        self.day = day
    }

    private var items: [TaskItem] {
        let boundary = min(1439, max(0, model.prefs.timetableStartMinute))
        let includeDone = state.timetableIncludeDone
        let date = day.startOfDay
        return ScheduleArchive.calendarTasks(model.tasks).filter { t in
            (TaskKinds.deadlineOnly(t.effectiveKind) || t.effectiveKind == TaskKinds.exam)
                && TimetableGeometry.displayDay(t.effectiveKind == TaskKinds.exam ? (t.startTime ?? t.deadline) : t.deadline, boundary) == date && (includeDone || !t.isCompleted)
        }
    }

    var body: some View {
        DialogFrame("\(Fmt.md.string(from: day)) 마감 일정", width: 660) {
            let list = items
            if list.isEmpty {
                Text("마감 일정이 없어요.").ff(14).foregroundStyle(Theme.muted)
            }
            ForEach(list) { task in
                Text("\(Fmt.time.string(from: task.deadline)) · \(task.title)")
                    .ff(14, bold: true)
                    .foregroundStyle(task.isCompleted ? Theme.muted : Theme.ink(task.effectiveKind))
                if !task.archived {
                    FocusLink("상세 편집") {
                        dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
                    }
                }
            }
        }
    }
}

// MARK: - 시각 미정 공부

struct UntimedDialog: View {
    let weekStart: Date
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var state = PlanningUIState.shared

    init(weekStart: Date) {
        self.weekStart = weekStart
    }

    var body: some View {
        let boundary = min(1439, max(0, model.prefs.timetableStartMinute))
        let info = TimetableData.build(model, week: weekStart.startOfDay, boundary: boundary,
                                       filter: state.timetableFilter, includeDone: state.timetableIncludeDone)
        DialogFrame("시각 미정 공부", width: 660) {
            if info.untimedCount == 0 {
                Text("시각 미정 공부가 없어요.").ff(14).foregroundStyle(Theme.muted)
            }
            ForEach(0..<info.pendingUntimed.count, id: \.self) { i in
                let item = info.pendingUntimed[i]
                FocusLink("\(Fmt.md.string(from: item.date)) · \(item.title) · \(WorkloadPlan.duration(item.minutes))") {
                    if let task = item.parentTask {
                        dialogs.open(.progress(taskId: task.id, stepId: item.step?.id))
                    }
                }
            }
            ForEach(0..<info.finishedUntimed.count, id: \.self) { i in
                let entry = info.finishedUntimed[i]
                Text("✓ \(Fmt.md.string(from: entry.day)) · \(entry.title)" + (entry.task.archived ? " · 보관됨" : ""))
                    .ff(13)
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

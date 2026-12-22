import SwiftUI
import AppKit
import FocusCore

// FOCUS Mac 1.0.9 — Windows 1.7.x "좌석 선택" re-planning (SeatPlannerView.cs), as in the agreed mockup:
// one week grid; free time that fits the selected item shows as pale green dashed seats (one per gap,
// "짧음" when too short), ⭐ marks recommended seats at the item's real length, grey stripes are
// unavailable or past time, red stripes are after the item's deadline. The original slot stays visible
// above the past stripes. Hovering a seat darkens it and shows "16:30–17:45에 놓기" by the cursor; the
// reason for a ⭐ shows at the bottom right. Nothing is saved here — `apply` gets the chosen offers.
struct SeatRequest {
    var keys: Set<String>
    var policy: RecoveryPlanner.Policy
    var blocks: [UnavailableBlock]? = nil
    var title = "일정 다시 배치"
    /// Returns an error to show, or nil when applied.
    var apply: @MainActor ([RecoveryPlanner.Offer]) -> String?
    let id = UUID().uuidString
}

private struct SeatItem: Identifiable {
    var source: RecoveryPlanner.Source
    var number: Int
    var blocked: String?
    var start: Date?
    var star = false
    var id: String { source.key }
    var minutes: Int { source.remaining }
    var kind: String { source.task.effectiveKind }
    var cutoff: Date? { source.cutoff.timeIntervalSince1970 > 32_000_000_000 ? nil : source.cutoff }
}

/// Everything fixed while the planner is open.
private struct SeatContext {
    var now: Date
    var today: Date
    var firstWeek: Date
    var lastWeek: Date
    var blocks: [UnavailableBlock]
    var baseBusy: [(start: Date, end: Date)]
    var slots: [CalendarSlot]
    var unavailable: [AvailabilityOccurrences.Occurrence]
    var gap: Int
    var bed: Date?
    var startMinute: Int
    var endMinute: Int
    var hour: CGFloat
    var dayCount: Int
    var height: CGFloat { CGFloat(endMinute - startMinute) / 60 * hour }
}

private enum SeatText {
    static func day(_ d: Date) -> String {
        Fmt.md.string(from: d) + " (" + StudyAvailability.dayLabel(d.dotNetWeekday) + ")"
    }

    static func clock(_ d: Date) -> String {
        Fmt.time.string(from: d)
    }

    static func range(_ a: Date, _ b: Date) -> String {
        clock(a) + "–" + clock(b)
    }
}

struct SeatPlannerView: View {
    let request: SeatRequest
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var context: SeatContext?
    @State private var items: [SeatItem] = []
    @State private var selected: String?
    @State private var week = Date()
    @State private var editing = false
    @State private var status = ""
    @State private var why = ""
    @State private var editDate = Date()
    @State private var editClock = ""
    @State private var editError = ""
    @State private var refusal: String?

    private let gutter: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            if let context {
                header(context)
                Rectangle().fill(MacAppearance.quietBorder).frame(height: 0.75)
                HStack(spacing: 0) {
                    list(context)
                        .frame(width: 280)
                        .background(Theme.field)
                    Rectangle().fill(MacAppearance.quietBorder).frame(width: 0.75)
                    gridArea(context)
                }
                Rectangle().fill(MacAppearance.quietBorder).frame(height: 0.75)
                footer(context)
            } else if let refusal {
                DialogFrame(request.title, width: 460) {
                    Text(refusal).ff(14).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("닫기") { dismiss() }.focusButton(.primary)
                    }
                }
            } else {
                ProgressView().padding(40)
            }
        }
        .frame(width: context == nil ? nil : min(1180, (NSScreen.main?.visibleFrame.width ?? 1280) - 60),
               height: context.map { min($0.height + 230, (NSScreen.main?.visibleFrame.height ?? 900) - 80) })
        .background(Theme.canvas)
        .onAppear(perform: prepare)
        .onExitCommand { dismiss() }
    }

    // MARK: - Setup

    private func prepare() {
        if context != nil || refusal != nil { return }
        let now = Date()
        let prefs = model.prefs
        let blocks = request.blocks.map { prefs.withEvents($0) } ?? prefs.effectiveBlocks
        let tasks = model.activeTasks
        let sources = RecoveryPlanner.sources(tasks, includeLife: true)
            .filter { request.keys.contains($0.key) }
            .sorted { a, b in
                if a.cutoff != b.cutoff { return a.cutoff < b.cutoff }
                if a.day != b.day { return a.day < b.day }
                return a.key < b.key
            }
        var list: [SeatItem] = []
        for s in sources {
            let blocked: String? = s.fixed ? "고정된 일정이에요"
                : model.isFocusLocked(s.task) ? "지금 집중 중인 일정이에요"
                : s.remaining <= 0 ? "남은 예상 시간이 없어요"
                : s.cutoff <= now ? "기한이 이미 지났어요" : nil
            list.append(SeatItem(source: s, number: list.count + 1, blocked: blocked))
        }
        if !list.contains(where: { $0.blocked == nil }) {
            refusal = list.isEmpty ? "옮길 일정을 찾지 못했어요." : list.map { "· \($0.source.title): \($0.blocked ?? "")" }.joined(separator: "\n")
            return
        }
        let moving = Set(list.filter { $0.blocked == nil }.map(\.source.key))
        let today = StudyTime.studyDay(now)
        let firstWeek = TimetableGeometry.monday(today)
        let lastWeek = firstWeek.addingDays(7 * 8)
        let horizon = lastWeek.addingDays(8)
        let gap = request.policy.gap
        let bed = request.policy.nightUntil
        var startMinute = 360
        var endMinute = 1380
        var hour: CGFloat = 40
        // 밤샘 shows tonight only, zoomed from an hour before now to bedtime.
        if let late = bed {
            endMinute = min(1440 + 360, max(420, Int((late.timeIntervalSince(today) / 3600).rounded(.up)) * 60))
            startMinute = min(endMinute - 60, max(360, Int((now.timeIntervalSince(today) / 3600).rounded(.down)) * 60 - 60))
            hour = min(150, max(32, 560 / (CGFloat(endMinute - startMinute) / 60)))
        }
        context = SeatContext(
            now: now, today: today, firstWeek: firstWeek, lastWeek: lastWeek, blocks: blocks,
            baseBusy: RecoveryPlanner.busy(tasks, blocks, from: now, until: horizon, liveEnd: model.focusReservedUntil, moving: moving, gap: gap),
            slots: ScheduleConflicts.slots(tasks).filter { !moving.contains($0.key) },
            unavailable: AvailabilityOccurrences.forTimetable(blocks, firstWeek.addingDays(-1), horizon),
            gap: gap, bed: bed, startMinute: startMinute, endMinute: endMinute, hour: hour, dayCount: bed == nil ? 7 : 1)
        items = list
        selected = list.first { $0.blocked == nil }?.id
        week = firstWeek
        status = defaultStatus()
    }

    // MARK: - Geometry and rules

    private func busy(for item: SeatItem, _ c: SeatContext) -> [(start: Date, end: Date)] {
        var list = c.baseBusy
        for o in items where o.id != item.id && o.blocked == nil {
            if let s = o.start {
                list.append((s.addingMinutes(-c.gap), s.addingMinutes(o.minutes + c.gap)))
            } else if let a = o.source.startAt, let z = o.source.endAt {
                // An item not moved (yet) keeps its original slot reserved.
                list.append((a.addingMinutes(-c.gap), z.addingMinutes(c.gap)))
            }
        }
        return list
    }

    private func span(_ item: SeatItem, _ day: Date, _ c: SeatContext) -> (open: Date, close: Date)? {
        var open: Date
        var close: Date
        if let b = c.bed {
            if day != c.today { return nil }
            open = c.now
            close = b
        } else {
            open = day.addingHours(6)
            close = day.addingHours(23)
        }
        if open < c.now { open = c.now }
        if let cut = item.cutoff, cut < close { close = cut }
        if let p = item.source.preparation, open < p.startOfDay { open = p.startOfDay }
        return close > open ? (open, close) : nil
    }

    private func gaps(_ item: SeatItem, _ day: Date, _ c: SeatContext) -> [SeatPlanner.Gap] {
        guard let s = span(item, day, c) else { return [] }
        return SeatPlanner.gaps(open: s.open, close: s.close, minutes: item.minutes, busy: busy(for: item, c))
    }

    private func stars(_ item: SeatItem, from: Date, days: Int, _ c: SeatContext) -> [SeatPlanner.Star] {
        var info: [SeatPlanner.DayInfo] = []
        for i in 0..<days {
            let day = from.addingDays(i)
            let g = gaps(item, day, c)
            if g.isEmpty { continue }
            info.append(SeatPlanner.DayInfo(day: day, gaps: g, wake: c.bed == nil ? NightCare.nightOf(c.blocks, day.addingDays(-1))?.end : nil,
                                            load: WorkloadPlan.calendarMinutesOn(model.activeTasks, day), goal: model.prefs.goalFor(day)))
        }
        return SeatPlanner.stars(info, minutes: item.minutes, cutoff: item.cutoff, exam: item.kind == TaskKinds.exam)
    }

    private var current: SeatItem? {
        items.first { $0.id == selected }
    }

    private var placedCount: Int {
        items.filter { $0.start != nil }.count
    }

    private var movingCount: Int {
        items.filter { $0.blocked == nil }.count
    }

    private func defaultStatus() -> String {
        guard let c = context else { return "" }
        // Say plainly when the selected item cannot fit anywhere shown.
        if let it = current, it.blocked == nil, it.start == nil {
            let from = c.bed != nil ? c.today : week
            let shown = (0..<c.dayCount).flatMap { gaps(it, from.addingDays($0), c) }
            if !shown.contains(where: \.fits) {
                let longest = shown.map(\.minutes).max() ?? 0
                let need = WorkloadPlan.duration(it.minutes)
                if let until = c.bed {
                    return "⚠ 시간이 부족해요 · \(SeatText.clock(until))까지 가장 긴 빈 시간 \(WorkloadPlan.duration(longest)) / 필요 \(need)"
                }
                return "⚠ 이번 주엔 들어갈 빈 시간이 없어요 (필요 \(need)) · ›로 다음 주를 보세요"
            }
        }
        return placedCount == 0 ? "빈 시간(초록 점선)을 누르거나 ⭐를 누르세요" : "\(placedCount)/\(movingCount)개 정함"
    }

    private func place(_ id: String, at: Date, star: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].start = at
        items[i].star = star
        editing = false
        selected = items.first { $0.blocked == nil && $0.start == nil }?.id ?? id
        status = "\(items[i].source.title) → \(SeatText.day(at)) \(SeatText.clock(at))"
    }

    private func jump(to item: SeatItem) {
        if let s = item.start {
            week = TimetableGeometry.monday(StudyTime.studyDay(s))
        }
    }

    // MARK: - Header and footer

    private func header(_ c: SeatContext) -> some View {
        HStack(spacing: 8) {
            Text(request.title).ff(17, bold: true).foregroundStyle(Theme.ink)
            Text("· \(movingCount)개" + (c.bed.map { " · \(SeatText.clock($0))까지" } ?? ""))
                .ff(13).foregroundStyle(Theme.muted)
            Spacer()
            if c.bed == nil {
                Button("‹") { week = week.addingDays(-7); status = defaultStatus() }
                    .focusButton(compact: true)
                    .disabled(week <= c.firstWeek)
                Text(Fmt.md.string(from: week) + " – " + Fmt.md.string(from: week.addingDays(6)))
                    .ff(14, bold: true).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 4)
                Button("›") { week = week.addingDays(7); status = defaultStatus() }
                    .focusButton(compact: true)
                    .disabled(week >= c.lastWeek)
                if week != c.firstWeek {
                    Button("이번 주") { week = c.firstWeek; status = defaultStatus() }
                        .focusButton(compact: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func footer(_ c: SeatContext) -> some View {
        HStack(spacing: 8) {
            Text(status)
                .ff(12.5)
                .foregroundStyle(status.hasPrefix("⚠") ? Theme.errorInk : Theme.muted)
                .lineLimit(2)
            Spacer()
            Button("⭐ 전부 추천대로") { placeAllStars(c) }
                .focusButton(size: 13, compact: true)
            Button("취소") { dismiss() }
                .focusButton(size: 13, compact: true)
            Button(placedCount > 0 ? "\(placedCount)개 적용" : "적용") { apply(c) }
                .focusButton(.primary, size: 13, compact: true)
                .disabled(placedCount == 0)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func placeAllStars(_ c: SeatContext) {
        var placed = 0
        for i in items.indices where items[i].blocked == nil && items[i].start == nil {
            guard let star = stars(items[i], from: c.today, days: c.bed != nil ? 1 : 21, c).first else { continue }
            items[i].start = star.start
            items[i].star = true
            placed += 1
        }
        selected = items.first { $0.blocked == nil && $0.start == nil }?.id ?? selected
        editing = false
        status = placed > 0 ? "⭐ \(placed)개를 추천대로 놓았어요" : "추천할 빈 시간이 없어요"
    }

    private func apply(_ c: SeatContext) {
        let reason = c.bed != nil ? "밤샘 배치" : nil
        let offers = items.compactMap { it -> RecoveryPlanner.Offer? in
            guard let s = it.start else { return nil }
            return RecoveryPlanner.Offer(source: it.source, start: s, end: s.addingMinutes(it.minutes),
                                         reason: reason ?? (it.star ? "추천 시간" : "직접 선택"))
        }
        if let error = request.apply(offers) {
            status = "⚠ " + error
        } else {
            dismiss()
        }
    }

    // MARK: - Left list

    private func list(_ c: SeatContext) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items) { it in
                    card(it, c)
                }
                legend
                    .padding(.top, 8)
            }
            .padding(10)
        }
    }

    private func badge(_ n: Int, active: Bool, size: CGFloat = 18) -> some View {
        Text("\(n)")
            .font(.system(size: size * 0.56, weight: .bold))
            .foregroundStyle(Theme.cardFill)
            .frame(width: size, height: size)
            .background(active ? Theme.ink : Theme.muted, in: Circle())
    }

    private func card(_ it: SeatItem, _ c: SeatContext) -> some View {
        let isSelected = it.id == selected
        let origin: String = {
            if let a = it.source.startAt {
                var text = "원래 \(SeatText.day(a)) \(SeatText.clock(a))"
                if TimetableGeometry.monday(StudyTime.studyDay(a)) < c.firstWeek { text += " · 지난 주" }
                return text
            }
            return "원래 \(SeatText.day(it.source.day)) · 시간 미정"
        }()
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                badge(it.number, active: it.blocked == nil)
                Text(TaskKinds.display(it.kind))
                    .ff(10.5, bold: true)
                    .foregroundStyle(TimetablePalette.ink(it.kind))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(TimetablePalette.surface(it.kind, done: false), in: Capsule())
                Text(it.source.title)
                    .ff(12.5, bold: true)
                    .foregroundStyle(it.blocked == nil ? Theme.ink : Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text("\(WorkloadPlan.duration(it.minutes)) · \(origin)")
                .ff(11.5).foregroundStyle(Theme.muted)
                .padding(.leading, 24)
                .fixedSize(horizontal: false, vertical: true)
            if let reason = it.blocked {
                Text(reason).ff(11.5).foregroundStyle(Theme.muted).padding(.leading, 24)
            } else if let s = it.start {
                HStack(spacing: 5) {
                    Text("→ \(SeatText.day(s)) \(SeatText.range(s, s.addingMinutes(it.minutes)))")
                        .ff(12, bold: true).foregroundStyle(Theme.ink)
                    Text(it.star ? "⭐" : "직접")
                        .ff(10.5, bold: it.star)
                        .foregroundStyle(it.star ? Theme.starInk : Theme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(it.star ? Theme.starSurface : Theme.buttonSurface, in: Capsule())
                }
                .padding(.leading, 24)
            } else {
                Text("→ 아직 안 정함").ff(11.5).foregroundStyle(Theme.muted).padding(.leading, 24)
            }
            if isSelected {
                HStack(spacing: 5) {
                    Button("🕘 시각 입력") { toggleEditor(it, c) }
                        .focusButton(size: 11.5, compact: true)
                    if it.start != nil {
                        Button("되돌리기") { revert(it.id) }
                            .focusButton(size: 11.5, compact: true)
                    }
                }
                .padding(.leading, 24)
                .padding(.top, 3)
                if editing {
                    editor(it, c)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Theme.cardFill : Theme.field, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous)
            .strokeBorder(isSelected ? Theme.ink : MacAppearance.quietBorder, lineWidth: isSelected ? 1.5 : 0.75)
            .allowsHitTesting(false))
        .contentShape(Rectangle())
        .onTapGesture {
            guard it.blocked == nil, selected != it.id else { return }
            selected = it.id
            editing = false
            jump(to: it)
            status = defaultStatus()
        }
    }

    private func revert(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].start = nil
        items[i].star = false
        status = defaultStatus()
    }

    private func toggleEditor(_ it: SeatItem, _ c: SeatContext) {
        editing.toggle()
        editError = ""
        let initial = it.start ?? (c.bed != nil ? SeatPlanner.ceil(c.now) : c.today.addingDays(1).addingHours(14))
        editDate = StudyTime.studyDay(initial)
        editClock = SeatText.clock(initial)
    }

    private func editor(_ it: SeatItem, _ c: SeatContext) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                DatePicker("", selection: $editDate, displayedComponents: .date)
                    .labelsHidden()
                    .frame(width: 118)
                TextField("", text: $editClock)
                    .textFieldStyle(.plain)
                    .ff(13)
                    .padding(.horizontal, 6)
                    .frame(width: 58, height: 26)
                    .macField()
                Button("놓기") { typed(it, c) }
                    .focusButton(size: 11.5, compact: true)
            }
            if !editError.isEmpty {
                Text(editError).ff(11.5).foregroundStyle(Theme.errorInk).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 24)
        .padding(.top, 4)
    }

    private func typed(_ it: SeatItem, _ c: SeatContext) {
        guard let minute = ClockText.parse(editClock) else {
            editError = "날짜와 HH:mm을 확인하세요."
            return
        }
        let day = editDate.startOfDay
        var at = day.addingMinutes(minute)
        // After midnight belongs to the same study day.
        if minute < 360 { at = at.addingDays(1) }
        let fits = gaps(it, day, c).contains { $0.fits && at >= $0.start && at.addingMinutes(it.minutes) <= $0.end }
        if !fits {
            editError = "그 시간엔 들어갈 수 없어요 (겹침 · 공부 불가 · 마감 이후 · 지난 시간)."
            return
        }
        place(it.id, at: at, star: false)
        if let placed = items.first(where: { $0.id == it.id }) { jump(to: placed) }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            legendRow("빈 시간 · 눌러서 놓기") { dashed(Theme.seatSurface, Theme.seatLine) }
            legendRow("너무 짧은 빈 시간") { dashed(Theme.seatSurface, Theme.seatLine).opacity(0.45) }
            legendRow("⭐ 추천") {
                RoundedRectangle(cornerRadius: 3).fill(Theme.starSurface)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.starLine, lineWidth: 2))
            }
            legendRow("공부 불가 · 지난 시간") {
                RoundedRectangle(cornerRadius: 3).fill(Theme.blockedFill)
                    .overlay(MacHatch(color: Theme.blockedStroke.opacity(0.5), spacing: 5).clipShape(RoundedRectangle(cornerRadius: 3)))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.blockedStroke, lineWidth: 1))
            }
            legendRow("마감 이후") {
                RoundedRectangle(cornerRadius: 3).fill(Color.clear)
                    .overlay(MacHatch(color: Theme.errorInk.opacity(0.35), spacing: 5).clipShape(RoundedRectangle(cornerRadius: 3)))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.errorInk, lineWidth: 1))
            }
            legendRow("새로 놓은 자리") {
                RoundedRectangle(cornerRadius: 3).fill(Theme.cardFill)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.ink, lineWidth: 2))
            }
            legendRow("원래 자리") { dashed(Theme.cardFill, Theme.muted) }
        }
    }

    private func legendRow<Swatch: View>(_ text: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 6) {
            swatch().frame(width: 22, height: 12)
            Text(text).ff(11.5).foregroundStyle(Theme.muted)
        }
    }

    private func dashed(_ fill: Color, _ stroke: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(fill)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(stroke, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])))
    }

    // MARK: - Week grid

    private func gridArea(_ c: SeatContext) -> some View {
        let first = c.bed != nil ? c.today : week
        let starList = current.map { stars($0, from: first, days: c.dayCount, c) } ?? []
        return VStack(spacing: 0) {
            GeometryReader { geo in
                let dayWidth = max(60, (geo.size.width - gutter) / CGFloat(c.dayCount))
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: gutter)
                        ForEach(0..<c.dayCount, id: \.self) { i in
                            let day = first.addingDays(i)
                            Text(SeatText.day(day))
                                .ff(12.5, bold: true)
                                .foregroundStyle(day == c.today ? Theme.accent : Theme.ink)
                                .frame(width: dayWidth, alignment: .leading)
                                .padding(.leading, 4)
                        }
                    }
                    .padding(.bottom, 4)
                    ScrollView(.vertical) {
                        HStack(alignment: .top, spacing: 0) {
                            hourLabels(c).frame(width: gutter, height: c.height, alignment: .topLeading)
                            ForEach(0..<c.dayCount, id: \.self) { i in
                                SeatDayColumn(planner: self, context: c, day: first.addingDays(i), width: dayWidth,
                                              stars: starList.filter { StudyTime.studyDay($0.start) == first.addingDays(i) })
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Text(why).ff(12).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(height: 18)
            .padding(.top, 4)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func hourLabels(_ c: SeatContext) -> some View {
        ZStack(alignment: .topLeading) {
            let stepMinutes = c.hour >= 60 ? 60 : 120
            ForEach(Array(stride(from: c.startMinute, to: c.endMinute, by: stepMinutes)), id: \.self) { m in
                Text(String(format: "%02d:00", (m / 60) % 24))
                    .ff(9.5)
                    .foregroundStyle(Theme.muted)
                    .offset(x: 2, y: CGFloat(m - c.startMinute) / 60 * c.hour + 1)
            }
        }
    }

    // Accessors for the column view.
    fileprivate var allItems: [SeatItem] { items }
    fileprivate var selectedItem: SeatItem? { current }
    fileprivate func gapsOn(_ item: SeatItem, _ day: Date, _ c: SeatContext) -> [SeatPlanner.Gap] { gaps(item, day, c) }
    fileprivate func pick(_ id: String, at: Date, star: Bool) { place(id, at: at, star: star) }
    fileprivate func select(_ id: String) {
        selected = id
        editing = false
        status = defaultStatus()
    }
    fileprivate func showStatus(_ text: String?) { status = text ?? defaultStatus() }
    fileprivate func showWhy(_ text: String) { why = text }
}

// MARK: - One day column

@MainActor
private struct SeatDayColumn: View {
    let planner: SeatPlannerView
    let context: SeatContext
    let day: Date
    let width: CGFloat
    let stars: [SeatPlanner.Star]
    @State private var hoverGap: Date?
    @State private var hint: (point: CGPoint, text: String)?

    private var c: SeatContext { context }
    private var a0: Date { day.addingMinutes(c.startMinute) }
    private var z0: Date { day.addingMinutes(c.endMinute) }

    private func y(_ t: Date) -> CGFloat {
        min(c.height, max(0, CGFloat(t.timeIntervalSince(day) / 60 - Double(c.startMinute)) / 60 * c.hour))
    }

    var body: some View {
        let it = planner.selectedItem
        ZStack(alignment: .topLeading) {
            Theme.field
            rules
            ForEach(Array(c.unavailable.filter { $0.start < z0 && $0.end > a0 }.enumerated()), id: \.offset) { _, o in
                block(o.title, kind: "불가", striped: true, faded: false).placed(top: y(o.start), bottom: y(o.end), width: width)
            }
            ForEach(Array(c.slots.filter { $0.start < z0 && $0.end > a0 }.enumerated()), id: \.offset) { _, s in
                block(s.title, kind: s.kind, striped: s.kind == TaskKinds.life, faded: true).placed(top: y(s.start), bottom: y(s.end), width: width)
            }
            if c.now > a0 {
                past.placed(top: 0, bottom: y(min(c.now, z0)), width: width, inset: 0)
            }
            if let it {
                deadline(it)
                ForEach(Array(planner.gapsOn(it, day, c).enumerated()), id: \.offset) { _, g in
                    seat(it, g)
                }
                ForEach(Array(stars.enumerated()), id: \.offset) { _, star in
                    starBlock(it, star)
                }
            }
            ForEach(planner.allItems.filter { o in o.blocked == nil && (o.id == it?.id || o.start != nil) }) { o in
                if let a = o.source.startAt, let z = o.source.endAt, a < z0, z > a0 {
                    ghost(o, current: o.id == it?.id).placed(top: y(a), bottom: y(z), width: width)
                }
            }
            ForEach(planner.allItems.filter { $0.start != nil }) { o in
                if let s = o.start, s < z0, s.addingMinutes(o.minutes) > a0 {
                    placedBlock(o, top: y(s), bottom: y(s.addingMinutes(o.minutes)))
                }
            }
            if c.now > a0 && c.now < z0 {
                Rectangle().fill(Theme.errorInk).frame(width: width, height: 2).offset(y: y(c.now) - 1).allowsHitTesting(false)
            }
            if let hint {
                Text(hint.text)
                    .ff(11.5, bold: true)
                    .foregroundStyle(Theme.cardFill)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .fixedSize()
                    .offset(x: hint.point.x + 14, y: hint.point.y + 14)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: c.height, alignment: .topLeading)
        .overlay(alignment: .leading) {
            Rectangle().fill(MacAppearance.quietBorder).frame(width: 0.75).allowsHitTesting(false)
        }
        .zIndex(hint != nil ? 1 : 0)
    }

    private var rules: some View {
        Canvas { context, size in
            var path = Path()
            var m = c.startMinute + 60
            while m < c.endMinute {
                let yy = CGFloat(m - c.startMinute) / 60 * c.hour
                path.move(to: CGPoint(x: 0, y: yy + 0.5))
                path.addLine(to: CGPoint(x: size.width, y: yy + 0.5))
                m += 60
            }
            context.stroke(path, with: .color(Theme.line.opacity(0.6)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    private func block(_ text: String, kind: String, striped: Bool, faded: Bool) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(TimetablePalette.surface(kind, done: false))
            .overlay {
                if striped {
                    MacHatch(color: Theme.blockedStroke.opacity(0.45)).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(TimetablePalette.border(kind), lineWidth: 1))
            .overlay(alignment: .topLeading) {
                SeatLabel(text: text, size: 10, color: TimetablePalette.ink(kind), bold: true)
            }
            .opacity(faded ? 0.5 : 1)
            .allowsHitTesting(false)
    }

    private var past: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.field.opacity(0.7)
            MacHatch(color: Theme.blockedStroke.opacity(0.4))
            SeatLabel(text: "지난 시간", size: 9.5, color: Theme.muted, bold: false, bottom: true)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func deadline(_ it: SeatItem) -> some View {
        if let cut = it.cutoff, cut < z0 {
            MacHatch(color: Theme.errorInk.opacity(0.22), spacing: 8, lineWidth: 4)
                .frame(width: width, height: max(0, c.height - y(max(cut, a0))))
                .offset(y: y(max(cut, a0)))
                .allowsHitTesting(false)
            if cut >= a0 {
                let ink = Theme.kind(it.kind)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 0))
                    p.addLine(to: CGPoint(x: width, y: 0))
                }
                .stroke(ink, style: StrokeStyle(lineWidth: 2, dash: [4, 2]))
                .frame(width: width, height: 2)
                .offset(y: y(cut))
                .allowsHitTesting(false)
                Text("\(it.kind == TaskKinds.exam ? "📝" : "📌") \(SeatText.clock(cut))")
                    .ff(10, bold: true)
                    .foregroundStyle(Theme.ink(it.kind))
                    .padding(.horizontal, 3)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 3))
                    .frame(width: width - 3, alignment: .trailing)
                    .offset(y: y(cut) + 2)
                    .allowsHitTesting(false)
            }
        }
    }

    // One pale dashed seat per free gap; darker on hover with a small dark hint by the cursor.
    private func seat(_ it: SeatItem, _ g: SeatPlanner.Gap) -> some View {
        let top = y(g.start)
        let h = max(2, y(g.end) - top - 1)
        let hovered = hoverGap == g.start
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return shape
            .fill(hovered ? Theme.seatHover : Theme.seatSurface)
            .overlay(shape.stroke(Theme.seatLine, style: StrokeStyle(lineWidth: 1.5, dash: hovered ? [] : [4, 3])))
            .overlay(alignment: .topLeading) {
                if h >= 15 {
                    Text(g.fits ? SeatText.range(g.start, g.end) : "짧음")
                        .ff(9.5)
                        .foregroundStyle(Theme.seatLine)
                        .opacity(g.fits ? 1 : 0.6)
                        .padding(.leading, 5)
                        .padding(.top, 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if g.fits && h >= 30 {
                    Text("＋").ff(12).foregroundStyle(Theme.seatLine).opacity(0.7).padding(.trailing, 5).padding(.bottom, 1)
                }
            }
            .opacity(g.fits ? 1 : 0.45)
            .frame(width: max(0, width - 6), height: h)
            .contentShape(Rectangle())
            .help(g.fits ? "" : "\(WorkloadPlan.duration(it.minutes))이 들어가기엔 짧아요")
            .onContinuousHover { phase in
                guard g.fits else { return }
                switch phase {
                case .active(let p):
                    hoverGap = g.start
                    if let s = SeatPlanner.fit(g, wanted: g.start.addingTimeInterval(Double(p.y / c.hour) * 3600), minutes: it.minutes) {
                        let text = "\(SeatText.range(s, s.addingMinutes(it.minutes)))에 놓기"
                        hint = (CGPoint(x: p.x + 3, y: p.y + top), text)
                        planner.showStatus(text)
                        NSCursor.pointingHand.set()
                    }
                case .ended:
                    hoverGap = nil
                    hint = nil
                    planner.showStatus(nil)
                    NSCursor.arrow.set()
                }
            }
            .gesture(SpatialTapGesture().onEnded { value in
                guard let s = SeatPlanner.fit(g, wanted: g.start.addingTimeInterval(Double(value.location.y / c.hour) * 3600), minutes: it.minutes) else { return }
                hint = nil
                hoverGap = nil
                planner.pick(it.id, at: s, star: false)
            })
            .offset(x: 3, y: top)
    }

    // ⭐ on its own line with the time underneath; the item's real length, ⭐ only when small.
    private func starBlock(_ it: SeatItem, _ star: SeatPlanner.Star) -> some View {
        let top = y(star.start)
        let h = max(6, y(star.end) - top - 1)
        let range = SeatText.range(star.start, star.end)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return shape
            .fill(Theme.starSurface)
            .overlay(shape.strokeBorder(Theme.starLine, lineWidth: h < 16 ? 1.5 : 2.5))
            .overlay {
                Group {
                    if h >= 28 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("⭐").ff(10.5).foregroundStyle(Theme.starInk)
                            Text(range).ff(11, bold: true).foregroundStyle(Theme.starInk)
                        }
                    } else if h >= 16 {
                        Text("⭐ " + range).ff(10.5, bold: true).foregroundStyle(Theme.starInk)
                    } else {
                        Text("⭐").font(.system(size: 9)).fixedSize()
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: h >= 30 ? .topLeading : .leading)
                .padding(.leading, 5)
                .padding(.top, h >= 30 ? 1 : 0)
            }
            .frame(width: max(0, width - 6), height: h)
            .contentShape(Rectangle())
            .help(range)
            .onHover { inside in
                planner.showWhy(inside ? "⭐ \(range) · \(star.why)" : "")
                if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
            .onTapGesture { planner.pick(it.id, at: star.start, star: true) }
            .offset(x: 3, y: top)
    }

    private func ghost(_ o: SeatItem, current: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return shape.fill(Theme.cardFill.opacity(0.95))
            .overlay(shape.stroke(Theme.kind(o.kind), style: StrokeStyle(lineWidth: 2, dash: [3, 2])))
            .overlay(alignment: .topLeading) {
                SeatLabel(text: current ? "원래 자리" : "\(o.number) 원래", size: 9.5, color: TimetablePalette.ink(o.kind), bold: true)
            }
            .allowsHitTesting(false)
    }

    private func placedBlock(_ o: SeatItem, top: CGFloat, bottom: CGFloat) -> some View {
        let h = max(6, bottom - top - 1)
        let start = o.start ?? c.now
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return shape.fill(TimetablePalette.surface(o.kind, done: false))
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: h < 16 ? 1.5 : 2))
            .overlay(alignment: h < 30 ? .leading : .topLeading) {
                if h >= 16 {
                    HStack(spacing: 4) {
                        Text("\(o.number)")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Theme.cardFill)
                            .frame(width: 15, height: 15)
                            .background(Theme.ink, in: Circle())
                        Text(o.source.title).ff(10, bold: true).foregroundStyle(TimetablePalette.ink(o.kind)).lineLimit(1)
                    }
                    .padding(.leading, 3)
                    .padding(.top, h < 30 ? 0 : 2)
                } else {
                    Text("\(o.number)").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.ink).padding(.leading, 5)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            .frame(width: max(0, width - 6), height: h)
            .contentShape(Rectangle())
            .help("\(o.source.title)\n\(Fmt.md.string(from: start)) \(SeatText.range(start, start.addingMinutes(o.minutes)))")
            .onTapGesture { planner.select(o.id) }
            .offset(x: 3, y: top)
    }
}

/// A label that disappears when its chunk is too short (no half-cut words).
private struct SeatLabel: View {
    var text: String
    var size: CGFloat
    var color: Color
    var bold: Bool
    var bottom = false

    var body: some View {
        GeometryReader { geo in
            if geo.size.height >= 15 {
                Text(text)
                    .ff(size, bold: bold)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 5)
                    .padding(.trailing, 4)
                    .padding(.top, bottom ? 0 : 2)
                    .padding(.bottom, bottom ? 3 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: bottom ? .bottomLeading : .topLeading)
            }
        }
        .allowsHitTesting(false)
    }
}

private extension View {
    /// Positions a chunk in a day column between two y values.
    func placed(top: CGFloat, bottom: CGFloat, width: CGFloat, inset: CGFloat = 3) -> some View {
        let h = max(0, bottom - top - (inset > 0 ? 1 : 0))
        return frame(width: max(0, width - inset * 2), height: h)
            .offset(x: inset, y: top)
            .opacity(bottom - top < 1 ? 0 : 1)
    }
}

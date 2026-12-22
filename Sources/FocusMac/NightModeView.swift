import SwiftUI
import FocusCore

// 밤샘 모드, ported from Windows 1.7.x NightWindow.cs. Tonight only: a later bedtime (and optionally
// a later wake-up) as dated sleep overrides, then the seat planner limited to tonight.
// The weekly sleep rule never changes.
struct NightModeView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var planning = false
    @State private var status = ""

    private var day: Date { model.todayStudyDay }
    private var active: NightRecord? { model.prefs.nightFor(day) }

    var body: some View {
        Group {
            if let active, !planning {
                DialogFrame("🌙 밤샘 중", width: 440) {
                    Text("오늘은 \(Fmt.time.string(from: active.bedtime))에 자기로 했어요." + (active.wake.map { " 기상 \(Fmt.time.string(from: $0))." } ?? ""))
                        .ff(14, bold: true).foregroundStyle(Theme.ink)
                    HStack(spacing: 6) {
                        Button("취침 시각 바꾸기") { planning = true }.focusButton()
                        Button("밤샘 끄기") { cancel(active) }.focusButton()
                    }
                    .padding(.top, 6)
                    Text("밤샘을 꺼도 밤 시간에 옮겨 둔 공부는 그대로예요. 필요하면 다시 배치하세요.").ff(12).foregroundStyle(Theme.muted)
                    StatusText(text: status)
                }
            } else {
                NightPlanView(current: active)
            }
        }
    }

    private func cancel(_ night: NightRecord) {
        let old = model.prefs
        model.prefs.unavailableBlocks = NightMode.remove(old.unavailableBlocks, night)
        model.prefs.allNighters = old.allNighters.filter { $0.day.startOfDay != night.day.startOfDay }
        if let error = model.savePrefsQuietly() {
            model.prefs = old
            status = error
            return
        }
        dismiss()
    }
}

extension SeatRequest: Identifiable {}

/// "🌙 오늘 밤샘하기": bedtime chips (nothing chosen at first), study · sleep bar, optional later wake-up,
/// tonight's candidates grouped by item with chips, free-time summary and caring warnings.
private struct NightPlanView: View {
    var current: NightRecord?
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var bed: Date?
    @State private var custom = ""
    @State private var laterWake = false
    @State private var wakeText = ""
    @State private var picked = Set<String>()
    @State private var sources: [RecoveryPlanner.Source] = []
    @State private var status = ""
    @State private var seatRequest: SeatRequest?
    @State private var loaded = false
    @State private var now = Date()

    private static let presets = ["00:30", "01:00", "02:00", "03:00"]

    private var day: Date { StudyTime.studyDay(now) }

    /// The plain schedule (an active night's overrides removed when re-planning).
    private var baseBlocks: [UnavailableBlock] {
        let blocks = model.prefs.unavailableBlocks
        return current.map { NightMode.remove(blocks, $0) } ?? blocks
    }

    private var normal: (start: Date, end: Date)? {
        NightCare.nightOf(model.prefs.withEvents(baseBlocks), day)
    }

    private func bedFor(_ minute: Int) -> Date {
        minute < 360 ? day.addingDays(1).addingMinutes(minute) : day.addingMinutes(minute)
    }

    var body: some View {
        DialogFrame("🌙 오늘 밤샘하기", width: 600) {
            Text("오늘 밤 한 번만 · 반복 취침 설정은 그대로" + (normal.map { " · 원래 취침 \(Fmt.time.string(from: $0.start))" } ?? ""))
                .ff(12).foregroundStyle(Theme.muted)
            section("몇 시에 잘 거예요?")
            HStack(spacing: 6) {
                ForEach(Self.presets, id: \.self) { p in
                    let at = bedFor(ClockText.parse(p) ?? 0)
                    Button(p) {
                        bed = at
                        custom = ""
                    }
                    .focusButton(compact: true)
                    .background(bed == at ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: MacAppearance.controlRadius))
                    .disabled(at <= now.addingMinutes(30))
                }
                TextField("HH:mm", text: $custom)
                    .textFieldStyle(.plain)
                    .ff(13)
                    .padding(.horizontal, 6)
                    .frame(width: 64, height: 30)
                    .macField()
                    .onChange(of: custom) { _, text in
                        if let m = ClockText.parse(text) { bed = bedFor(m) }
                    }
            }
            section("공부 · 수면")
            sleepBar
            wakeRow
            section("오늘 밤 끝낼 것 (마감 가까운 순)")
            taskList
            summary
            warnings
            StatusText(text: status.isEmpty ? (bed == nil ? nil : parse().error) : status)
            HStack {
                Spacer()
                Button("취소") { dismiss() }.focusButton()
                Button(bed == nil ? "잘 시각을 골라 주세요" : picked.isEmpty ? "밤샘만 켜기" : "배치 미리보기 →") { go() }
                    .focusButton(.primary)
                    .disabled(parse().error != nil)
            }
            .padding(.top, 6)
        }
        .onAppear(perform: load)
        .sheet(item: $seatRequest) { request in
            SeatPlannerView(request: request).environmentObject(model)
        }
    }

    private func section(_ text: String) -> some View {
        Text(text).ff(13, bold: true).foregroundStyle(Theme.muted).padding(.top, 8)
    }

    private func load() {
        if loaded { return }
        loaded = true
        now = Date()
        bed = current?.bedtime
        if let n = normal {
            wakeText = Fmt.time.string(from: current?.wake ?? n.end.addingHours(2))
        }
        laterWake = current?.wake != nil
        let tasks = model.activeTasks
        sources = Array(RecoveryPlanner.sources(tasks, includeLife: true)
            .filter { s in
                !s.fixed && s.remaining > 0 && s.cutoff > now && !model.isFocusLocked(s.task) && s.task.countsAsStudy &&
                    (s.day <= day.addingDays(1) || s.cutoff <= now.addingDays(3) || (s.startAt.map { $0 < now } ?? false))
            }
            .sorted { $0.cutoff != $1.cutoff ? $0.cutoff < $1.cutoff : $0.day < $1.day }
            .prefix(14))
        picked = Set(sources.filter { s in s.cutoff <= now.addingHours(36) || (s.startAt.map { $0 < now } ?? false) }.map(\.key))
    }

    // MARK: Rules

    private func parse() -> (bed: Date?, wake: Date?, error: String?) {
        guard let chosen = bed else { return (nil, nil, "잘 시각을 골라 주세요.") }
        if chosen <= now.addingMinutes(30) { return (nil, nil, "지금보다 30분 이상 뒤로 정하세요.") }
        if chosen > day.addingDays(1).addingHours(6) { return (nil, nil, "새벽 6시 전까지만 정할 수 있어요.") }
        var wake: Date?
        if laterWake {
            guard let m = ClockText.parse(wakeText) else { return (nil, nil, "기상 시각을 HH:mm으로 입력하세요.") }
            let w = day.addingDays(1).addingMinutes(m)
            if w <= chosen.addingHours(1) { return (nil, nil, "기상 시각이 취침보다 늦어야 해요.") }
            if let n = normal, w > n.end, let blocker = blocker(n.end, w) { return (nil, nil, "기상을 늦추면 \(blocker)과 겹쳐요.") }
            wake = w
        }
        return (chosen, wake, nil)
    }

    /// Only real commitments (classes, work, exams, fixed or life plans) block a later wake-up.
    private func blocker(_ from: Date, _ to: Date) -> String? {
        let others = AvailabilityOccurrences.between(model.prefs.withEvents(baseBlocks).filter { !NightCare.isNightSleep($0) }, from, to)
            .map { ($0.title, $0.start) }
        let slots = ScheduleConflicts.slots(model.activeTasks)
            .filter { $0.start < to && $0.end > from && ($0.official || $0.fixed || $0.kind == TaskKinds.life) }
            .map { ($0.title, $0.start) }
        guard let first = (others + slots).min(by: { $0.1 < $1.1 }) else { return nil }
        return "\(Fmt.time.string(from: first.1)) \(first.0)"
    }

    private func movable(_ from: Date, _ to: Date) -> Int {
        ScheduleConflicts.slots(model.activeTasks)
            .filter { $0.start < to && $0.end > from && !$0.official && !$0.fixed && $0.kind != TaskKinds.life }
            .count
    }

    // MARK: Parts

    private var sleepBar: some View {
        let clockNow = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        return GeometryReader { geo in
            if let chosen = bed {
                let wakeAt = parse().wake ?? normal?.end ?? chosen.addingHours(7)
                let study = max(0, chosen.timeIntervalSince(clockNow) / 60)
                let sleep = max(0, wakeAt.timeIntervalSince(chosen) / 60)
                let total = max(1, study + sleep)
                HStack(spacing: 0) {
                    barPart("공부 ~\(Fmt.time.string(from: chosen)) · \(WorkloadPlan.duration(Int(study)))", fill: Theme.nightInk, ink: Theme.cardFill)
                        .frame(width: max(40, geo.size.width * study / total))
                    barPart("수면 \(WorkloadPlan.duration(Int(sleep))) · 기상 \(Fmt.time.string(from: wakeAt))", fill: Theme.nightSurface, ink: Theme.nightInk)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                // No bedtime yet: sleep if going to bed now (or at the usual time, if that is still ahead).
                let from = normal.map { $0.start > clockNow ? $0.start : clockNow } ?? clockNow
                let rise = normal?.end ?? clockNow.addingHours(7)
                let rest = max(0, Int(rise.timeIntervalSince(from) / 60))
                barPart(from == clockNow ? "지금 자면 수면 \(WorkloadPlan.duration(rest)) · 기상 \(Fmt.time.string(from: rise))"
                                         : "원래대로 \(Fmt.time.string(from: from))에 자면 수면 \(WorkloadPlan.duration(rest)) · 기상 \(Fmt.time.string(from: rise))",
                        fill: Theme.nightSurface, ink: Theme.nightInk)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .frame(height: 26)
    }

    private func barPart(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .ff(11, bold: true)
            .foregroundStyle(ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill)
    }

    private var wakeRow: some View {
        let note: String = {
            guard let n = normal else { return "(등록된 취침이 없어요)" }
            guard let m = ClockText.parse(wakeText) else { return "" }
            let later = day.addingDays(1).addingMinutes(m)
            if later <= n.end { return "(원래 기상 \(Fmt.time.string(from: n.end)))" }
            if let b = blocker(n.end, later) { return "(\(b) 있어서 못 늦춰요)" }
            let moving = movable(n.end, later)
            return moving > 0 ? "(그 사이 공부 계획 \(moving)개는 나중에 다시 배치)" : "(그 사이 일정 없음 ✓)"
        }()
        return HStack(spacing: 6) {
            Toggle("기상도 늦추기 →", isOn: $laterWake)
                .toggleStyle(.checkbox)
                .ff(13)
                .disabled(normal == nil)
            TextField("HH:mm", text: $wakeText)
                .textFieldStyle(.plain)
                .ff(13)
                .padding(.horizontal, 6)
                .frame(width: 64, height: 28)
                .macField()
            Text(note).ff(12).foregroundStyle(Theme.muted)
        }
        .padding(.top, 6)
    }

    private func pill(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .ff(11, bold: true)
            .foregroundStyle(ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(fill, in: Capsule())
    }

    @ViewBuilder
    private var taskList: some View {
        if sources.isEmpty {
            Text("오늘 밤 옮길 공부가 없어요. 밤샘만 켤 수 있어요.").ff(12.5).foregroundStyle(Theme.muted)
        } else {
            let groups = Dictionary(grouping: sources, by: { $0.task.id })
                .values
                .map { $0.sorted { a, b in a.cutoff != b.cutoff ? a.cutoff < b.cutoff : (a.startAt ?? a.day) < (b.startAt ?? b.day) } }
                .sorted { a, b in
                    let ca = a.map(\.cutoff).min()!
                    let cb = b.map(\.cutoff).min()!
                    return ca != cb ? ca < cb : a.map(\.day).min()! < b.map(\.day).min()!
                }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, list in
                    if index > 0 {
                        Rectangle().fill(MacAppearance.quietBorder).frame(height: 0.75).padding(.vertical, 5)
                    }
                    group(list)
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ list: [RecoveryPlanner.Source]) -> some View {
        let task = list[0].task
        let kind = task.effectiveKind
        let cutoff = list.map(\.cutoff).min() ?? .distantFuture
        let steps = list.contains { $0.step != nil }
        let due = cutoff.timeIntervalSince1970 > 32_000_000_000 ? "" : "\(kind == TaskKinds.exam ? "📝" : "📌") \(Fmt.monthDayTime.string(from: cutoff))"
        if steps {
            HStack(spacing: 5) {
                pill(TaskKinds.display(kind), fill: TimetablePalette.surface(kind, done: false), ink: TimetablePalette.ink(kind))
                Text(task.title).ff(13, bold: true).foregroundStyle(Theme.ink).lineLimit(1)
                if !due.isEmpty { pill(due, fill: Theme.buttonSurface, ink: Theme.ink(kind)) }
            }
        }
        ForEach(list, id: \.key) { x in
            Toggle(isOn: Binding(get: { picked.contains(x.key) }, set: { on in
                if on { picked.insert(x.key) } else { picked.remove(x.key) }
            })) {
                HStack(spacing: 5) {
                    if !steps { pill(TaskKinds.display(kind), fill: TimetablePalette.surface(kind, done: false), ink: TimetablePalette.ink(kind)) }
                    Text(steps && x.step != nil ? x.step!.title : x.title)
                        .ff(12.5, bold: !steps).foregroundStyle(Theme.ink).lineLimit(1)
                    pill("남은 " + WorkloadPlan.duration(x.remaining), fill: Theme.nightSurface, ink: Theme.nightInk)
                    if let planned = x.startAt { pill("원래 " + Fmt.monthDayTime.string(from: planned), fill: Theme.buttonSurface, ink: Theme.muted) }
                    if !steps && !due.isEmpty { pill(due, fill: Theme.buttonSurface, ink: Theme.ink(kind)) }
                }
            }
            .toggleStyle(.checkbox)
            .padding(.leading, steps ? 18 : 0)
            .padding(.vertical, 2)
        }
    }

    private var summary: some View {
        let need = sources.filter { picked.contains($0.key) }.reduce(0) { $0 + $1.remaining }
        var text = ""
        var short = false
        if let chosen = bed {
            let tonight = model.prefs.withEvents(NightMode.plan(baseBlocks, day: day, bedtime: chosen, wake: nil))
            let busy = RecoveryPlanner.busy(model.activeTasks, tonight, from: now, until: chosen.addingHours(1),
                                            liveEnd: model.focusReservedUntil, moving: picked, gap: 0)
            let free = SeatPlanner.gaps(open: now, close: chosen, minutes: 1, busy: busy, shortest: 1).reduce(0) { $0 + $1.minutes }
            if need == 0 {
                text = "쓸 수 있는 시간 \(WorkloadPlan.duration(free))"
            } else {
                text = "선택 \(WorkloadPlan.duration(need)) / 쓸 수 있는 시간 \(WorkloadPlan.duration(free)) → " +
                    (free >= need ? "여유 \(WorkloadPlan.duration(free - need))" : "부족 \(WorkloadPlan.duration(need - free))")
                short = free < need
            }
        } else if need > 0 {
            text = "선택 \(WorkloadPlan.duration(need)) · 잘 시각을 고르면 쓸 수 있는 시간을 계산해요"
        }
        return Text(text).ff(12.5, bold: true).foregroundStyle(short ? Theme.errorInk : Theme.ink).padding(.top, 6)
    }

    @ViewBuilder
    private var warnings: some View {
        let p = parse()
        if let chosen = p.bed, let exam = model.activeTasks
            .filter({ $0.effectiveKind == TaskKinds.exam && !$0.isCompleted && ($0.startTime.map { $0 > now && $0 <= chosen.addingHours(16) } ?? false) })
            .min(by: { ($0.startTime ?? .distantFuture) < ($1.startTime ?? .distantFuture) }) {
            note("⚠ \(Fmt.monthDayTime.string(from: exam.startTime ?? chosen))에 \(exam.title) 시험이 있어요. 시험 전날 늦게 자면 기억 정리가 덜 돼서 오히려 손해일 수 있어요. 01:00 전에 자는 걸 권해요.",
                 fill: Theme.soonSurface, ink: Theme.soonInk)
        }
        if let chosen = p.bed {
            let wakeAt = p.wake ?? normal?.end ?? chosen.addingHours(7)
            let sleep = wakeAt.timeIntervalSince(chosen) / 60
            if sleep < 240 {
                note("⚠ 수면이 \(WorkloadPlan.duration(Int(max(0, sleep))))밖에 안 돼요. 내일 집중이 크게 떨어질 수 있어요.", fill: Theme.soonSurface, ink: Theme.soonInk)
            }
        }
        let others = model.prefs.allNighters.filter { $0.day.startOfDay != current?.day.startOfDay }
        let concern = NightCare.check(NightCare.merge(others, NightCare.detect(model.prefs.focusRecords, model.prefs.effectiveBlocks,
                                                                                from: day.addingDays(-7), to: day.addingDays(-1))), day)
        if concern.lastWeek >= 1 {
            note("💤 최근 7일 중 벌써 밤샘 \(concern.lastWeek)번이에요." +
                 (concern.backToBack || concern.lastWeek >= 2 ? " 몸이 회복할 틈이 필요해요. 오늘은 일찍 마무리하는 것도 방법이에요." : " 무리하지 말아요."),
                 fill: Theme.nowSurface, ink: Theme.ink)
        }
    }

    private func note(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .ff(12.5)
            .foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
            .padding(.top, 6)
    }

    // MARK: Apply

    private func go() {
        let p = parse()
        guard let chosen = p.bed else {
            status = p.error ?? ""
            return
        }
        status = ""
        let blocks = NightMode.plan(baseBlocks, day: day, bedtime: chosen, wake: p.wake)
        let record = NightRecord(day: day, bedtime: chosen, originalBedtime: normal?.start, originalWake: normal?.end, wake: p.wake)
        let policy = RecoveryPlanner.Policy(rest: false, nightUntil: chosen, chain: true, manual: true, restMinutes: model.prefs.scheduleRestMinutes)
        if picked.isEmpty {
            if let error = save(blocks, record, offers: [], policy: policy) { status = error } else { dismiss() }
            return
        }
        seatRequest = SeatRequest(keys: picked, policy: policy, blocks: blocks, title: "🌙 오늘 밤 배치") { offers in
            if let error = save(blocks, record, offers: offers, policy: policy) { return error }
            DispatchQueue.main.async { dismiss() }
            return nil
        }
    }

    /// Saves tonight's overrides and record, then the chosen offers; rolls everything back on failure.
    private func save(_ blocks: [UnavailableBlock], _ record: NightRecord, offers: [RecoveryPlanner.Offer], policy: RecoveryPlanner.Policy) -> String? {
        let old = model.prefs
        model.prefs.unavailableBlocks = blocks
        let keepFrom = day.addingDays(-400)
        model.prefs.allNighters = old.allNighters.filter { $0.day.startOfDay != day.startOfDay && $0.day >= keepFrom } + [record]
        if let error = model.savePrefsQuietly() {
            model.prefs = old
            return error
        }
        if !offers.isEmpty {
            let result = model.applyRecoveryPlan(offers, policy: policy)
            if !result.succeeded {
                model.prefs = old
                _ = model.savePrefsQuietly()
                return result.message
            }
        }
        return nil
    }
}

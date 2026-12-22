import Foundation

// MARK: - RecoverySlots

/// Pure interval helpers. All lengths and endpoints are real clock times.
public enum RecoverySlots {
    public static func overlaps(_ start: Date, _ end: Date, _ otherStart: Date, _ otherEnd: Date) -> Bool {
        start < otherEnd && end > otherStart
    }

    /// Rounds up to the next 5-minute wall-clock boundary.
    static func roundUp5(_ time: Date) -> Date {
        let t = time.timeIntervalSince1970
        let q = 300.0
        let rest = t - (t / q).rounded(.down) * q
        if rest < 0.0005 { return time }
        return Date(timeIntervalSince1970: (t / q).rounded(.down) * q + q)
    }

    /// Earliest 5-minute aligned start for `minutes` inside [from, until) avoiding reservations.
    public static func firstFit(_ from: Date, _ until: Date, _ minutes: Int, _ reserved: [(Date, Date)]) -> Date? {
        if minutes <= 0 || until <= from { return nil }
        var cursor = roundUp5(from)
        let duration = Double(minutes) * 60
        let blocks = reserved.filter { $0.1 > $0.0 && $0.1 > from && $0.0 < until }.enumerated().sorted { x, y in
            if x.element.0 != y.element.0 { return x.element.0 < y.element.0 }
            if x.element.1 != y.element.1 { return x.element.1 < y.element.1 }
            return x.offset < y.offset
        }.map { $0.element }
        for block in blocks {
            if block.1 <= cursor { continue }
            let finish = cursor.addingTimeInterval(duration)
            if finish <= block.0 && finish <= until { return cursor }
            if block.0 < finish { cursor = roundUp5(block.1) }
            if cursor.addingTimeInterval(duration) > until { return nil }
        }
        return cursor.addingTimeInterval(duration) <= until ? cursor : nil
    }
}

// MARK: - RecoveryPlanner (일정 복구 / 갑작스러운 일정 · 재계획)

/// Suggestions reserve both old slots and proposed new slots, so any checked
/// subset stays safe even when another suggested move is declined.
public enum RecoveryPlanner {
    public struct Source: Equatable {
        public var task: TaskItem
        public var step: TaskStep?
        public var day: Date
        public var start: Int?
        public var end: Int?
        public var progress: Int
        public var estimate: Int
        /// Date.distantFuture for plain study.
        public var cutoff: Date
        public var preparation: Date?
        public var priority: String
        public var fixed: Bool

        public var key: String { ScheduleConflicts.key(task.id, step?.id) }

        public var title: String {
            step == nil ? task.title : task.title + " · " + (step?.title ?? "")
        }

        public var remaining: Int {
            TaskItem.remaining(estimate, progress)
        }

        public var startAt: Date? {
            guard let s = start, let e = end, StudyTime.duration(s, e) != nil else { return nil }
            return day.startOfDay.adding(seconds: s)
        }

        public var endAt: Date? {
            guard let s = start, let e = end, StudyTime.duration(s, e) != nil else { return nil }
            return StudyTime.endAt(day, s, e)
        }

        /// C# record equality (task and step compared by identity, other fields by value).
        public func sameSource(_ o: Source) -> Bool {
            task.id == o.task.id && step?.id == o.step?.id && day == o.day && start == o.start && end == o.end
                && progress == o.progress && estimate == o.estimate && cutoff == o.cutoff && preparation == o.preparation
                && priority == o.priority && fixed == o.fixed
        }
    }

    public struct Offer: Equatable {
        public var source: Source
        public var start: Date
        public var end: Date
        public var reason: String

        public init(source: Source, start: Date, end: Date, reason: String) {
            self.source = source
            self.start = start
            self.end = end
            self.reason = reason
        }
    }

    public struct Unplaced: Equatable {
        public var title: String
        public var reason: String
        public var canExtend: Bool
    }

    /// Default: selected week, then next week. Extension is explicit in UI.
    public struct Policy: Equatable {
        public var extraWeeks: Int
        public var rest: Bool
        public var nightUntil: Date?
        public var balance: Bool
        public var chain: Bool
        public var manual: Bool
        public var restMinutes: Int

        public init(extraWeeks: Int = 1, rest: Bool = false, nightUntil: Date? = nil, balance: Bool = false, chain: Bool = false, manual: Bool = false, restMinutes: Int = 10) {
            self.extraWeeks = extraWeeks
            self.rest = rest
            self.nightUntil = nightUntil
            self.balance = balance
            self.chain = chain
            self.manual = manual
            self.restMinutes = restMinutes
        }

        public var gap: Int { rest ? clamp(restMinutes, 0, 60) : 0 }
    }

    public struct Result: Equatable {
        public var offers: [Offer]
        public var unplaced: [Unplaced]
    }

    struct Reservation {
        var key: String?
        var start: Date
        var end: Date
        var study: Bool
    }

    public static func sources(_ tasks: [TaskItem], includeLife: Bool = false) -> [Source] {
        var result: [Source] = []
        for task in tasks where (includeLife || task.countsAsStudy) && !task.isCompleted && !task.archived {
            func create(_ step: TaskStep?) -> Source {
                let (start, end) = StudyTime.times(task, step)
                var cutoff = task.effectiveKind == TaskKinds.study ? Date.distantFuture : WorkloadPlan.cutoff(task)
                if let goal = task.goalDeadline, goal < cutoff { cutoff = goal }
                return Source(task: task, step: step, day: (step?.plannedDate ?? WorkloadPlan.defaultDay(task)).startOfDay,
                              start: start, end: end, progress: step?.effectiveProgress ?? task.overallProgress,
                              estimate: StudyTime.effectiveEstimate(task, step), cutoff: cutoff, preparation: task.preparationDate,
                              priority: task.priority, fixed: ScheduleConflicts.fixed(task, step))
            }
            let steps = task.steps
            if steps.isEmpty {
                // A bare exam/assignment has no timed study slot of its own.
                if task.effectiveKind == TaskKinds.study && task.overallProgress < 100 {
                    result.append(create(nil))
                }
            } else {
                for step in steps where step.effectiveProgress < 100 {
                    result.append(create(step))
                }
            }
        }
        return result
    }

    static func makeReserved(_ tasks: [TaskItem], _ sources: [Source], _ blocks: [UnavailableBlock], _ from: Date, _ until: Date, _ liveEnd: Date?) -> [Reservation] {
        var list: [Reservation] = []
        for s in sources {
            if let a = s.startAt, let b = s.endAt {
                list.append(Reservation(key: s.key, start: a, end: b, study: true))
            }
        }
        for life in ScheduleConflicts.slots(tasks.filter { !$0.countsAsStudy }) {
            list.append(Reservation(key: life.key, start: life.start, end: life.end, study: true))
        }
        for exam in tasks where !exam.archived && exam.effectiveKind == TaskKinds.exam {
            if let s = exam.startTime, exam.deadline > s {
                list.append(Reservation(key: nil, start: s, end: exam.deadline, study: true))
            }
        }
        var day = from.startOfDay
        while day < until {
            for x in StudyAvailability.slices(blocks, day) {
                list.append(Reservation(key: nil, start: day.addingMinutes(x.start), end: day.addingMinutes(x.end), study: false))
            }
            day = day.addingDays(1)
        }
        if let end = liveEnd, end > from {
            list.append(Reservation(key: nil, start: from, end: end, study: true))
        }
        return list
    }

    static func used(_ work: [PlanEntry], _ moving: Source, _ day: Date, _ actual: (Date) -> Int, _ accepted: [Offer]) -> Int {
        var total = max(0, actual(day))
        for x in work where x.date == day {
            if x.isLegacy || x.parentTask?.id != moving.task.id || x.step?.id != moving.step?.id {
                total += x.minutes
            }
        }
        for x in accepted where StudyTime.studyDay(x.start) == day {
            total += x.source.remaining
        }
        return total
    }

    static func inScope(_ s: Source, _ weekStart: Date, _ until: Date) -> Bool {
        let d = StudyTime.startStudyDay(s.day, s.start, s.end)
        return d >= weekStart.startOfDay && d < until
    }

    static func isLive(_ s: Source, _ liveTaskId: String?) -> Bool {
        liveTaskId != nil && s.task.id == liveTaskId
    }

    static func occupied(_ reserved: [Reservation], _ key: String, _ gap: Int) -> [(Date, Date)] {
        reserved.filter { $0.key != key }.map { b in
            (b.start.addingMinutes(b.study ? -gap : 0), b.end.addingMinutes(b.study ? gap : 0))
        }
    }

    private static func sourceWorkKey(_ taskId: String, _ stepId: String?, _ date: Date) -> String {
        taskId + "|" + (stepId ?? "\u{0}") + "|" + String(Int64(date.timeIntervalSince1970))
    }

    /// AUTO recovery proposal (read-only until applied).
    public static func propose(_ items: [TaskItem], _ blocks: [UnavailableBlock], now: Date, weekStart: Date, dailyGoal: Int, actual: @escaping (Date) -> Int,
                               liveTaskId: String? = nil, liveEnd: Date? = nil, policy options: Policy? = nil, onlyKeys: Set<String>? = nil, goalFor: ((Date) -> Int)? = nil) -> Result {
        let policy = options ?? Policy()
        let tasks = items
        let sources = RecoveryPlanner.sources(tasks)
        let work = WorkloadPlan.remaining(tasks)
        let scopeEnd = weekStart.startOfDay.addingDays(7)
        let until = policy.nightUntil ?? scopeEnd.addingDays(7 * clamp(policy.extraWeeks, 0, 52))
        var reserved = makeReserved(tasks, sources, blocks, now, until, liveEnd)
        var offers: [Offer] = []
        var unplaced: [Unplaced] = []
        if until <= now { return Result(offers: offers, unplaced: unplaced) }
        var dayWork: [Date: Int] = [:]
        var sourceWork: [String: Int] = [:]
        for e in work {
            dayWork[e.date, default: 0] += e.minutes
            if !e.isLegacy, let t = e.parentTask {
                sourceWork[sourceWorkKey(t.id, e.step?.id, e.date), default: 0] += e.minutes
            }
        }
        var credits: [Date: Int] = [:]
        var offeredWork: [Date: Int] = [:]
        func originalLoad(_ day: Date) -> Int {
            let credit: Int
            if let c = credits[day] {
                credit = c
            } else {
                credit = max(0, actual(day))
                credits[day] = credit
            }
            return credit + (dayWork[day] ?? 0)
        }
        func destinationLoad(_ day: Date) -> Int {
            originalLoad(day) + (offeredWork[day] ?? 0)
        }
        func usedByOthers(_ source: Source, _ day: Date) -> Int {
            destinationLoad(day) - (sourceWork[sourceWorkKey(source.task.id, source.step?.id, day)] ?? 0)
        }
        let scoped = sources.filter { s in
            let inside = onlyKeys == nil ? inScope(s, weekStart, scopeEnd) : (onlyKeys?.contains(s.key) ?? false)
            return inside && !isLive(s, liveTaskId)
        }
        let scope = scoped.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.cutoff != b.cutoff { return a.cutoff < b.cutoff }
            let ra = TaskPriority.rank(a.priority)
            let rb = TaskPriority.rank(b.priority)
            if ra != rb { return ra > rb }
            if a.remaining != b.remaining { return a.remaining > b.remaining }
            if a.day != b.day { return a.day < b.day }
            if a.key != b.key { return a.key < b.key }
            return x.offset < y.offset
        }.map { $0.element }
        for source in scope {
            let start = source.startAt
            let end = source.endAt
            let late: Bool
            if let e = end {
                late = e <= now
            } else {
                late = source.day < now.startOfDay
            }
            var conflict = false
            if let s = start, let e = end {
                conflict = occupied(reserved, source.key, policy.gap).contains { RecoverySlots.overlaps(s, e, $0.0, $0.1) }
                    || StudyTime.conflicts(blocks, source.day, source.start, source.end)
            }
            let missedDeadline: Bool
            if let e = end {
                missedDeadline = e > source.cutoff
            } else {
                missedDeadline = source.day > source.cutoff.startOfDay
            }
            let originalDay = StudyTime.startStudyDay(source.day, source.start, source.end)
            let load = originalLoad(originalDay)
            let overloaded = load > dailyGoal
            let needsRecovery = late || conflict || missedDeadline || overloaded
            let important = TaskPriority.important(source.priority) || (source.cutoff != Date.distantFuture && source.cutoff <= now.addingDays(7) && source.priority != "낮음")
            let balance = policy.balance && !needsRecovery && (load >= 240 || important)
            if policy.balance ? !balance : !needsRecovery { continue }
            if source.fixed {
                unplaced.append(Unplaced(title: source.title, reason: "고정된 일정입니다. 직접 고정을 해제해야 자동 이동할 수 있습니다.", canExtend: false))
                continue
            }
            if let s = start, let e = end, s <= now && e > now { continue }
            if source.remaining <= 0 {
                if !policy.balance {
                    unplaced.append(Unplaced(title: source.title, reason: "남은 예상 시간을 먼저 입력하세요.", canExtend: false))
                }
                continue
            }
            if source.cutoff <= now {
                if !policy.balance {
                    unplaced.append(Unplaced(title: source.title, reason: "공식 기한 또는 목표 마감이 이미 지났습니다.", canExtend: false))
                }
                continue
            }
            let reason: String
            if balance {
                reason = "부하 균형 / 중요 일정 앞당기기"
            } else if late {
                reason = "지나간 공부 계획"
            } else if missedDeadline {
                reason = "마감 전 배치"
            } else if conflict {
                reason = "예약 또는 불가 시간 충돌"
            } else {
                reason = "일일 목표 시간 초과"
            }
            var windows: [(Date, Date)] = []
            if let bed = policy.nightUntil {
                // The user's explicit one-off override may span midnight.
                windows.append((now, bed))
            } else {
                var date = now.startOfDay > weekStart.startOfDay ? now.startOfDay : weekStart.startOfDay
                while date < until && date < source.cutoff {
                    windows.append((maxDate(date.addingHours(6), now), date.addingHours(23)))
                    date = date.addingDays(1)
                }
            }
            var found = false
            for window in windows {
                var a = window.0
                let z = window.1 < source.cutoff ? window.1 : source.cutoff
                if let prep = source.preparation, a < prep.startOfDay { a = prep.startOfDay }
                if a >= z { continue }
                let date = StudyTime.studyDay(a)
                if policy.nightUntil == nil && usedByOthers(source, date) + source.remaining > (goalFor?(date) ?? dailyGoal) { continue }
                if balance {
                    let destination = destinationLoad(date)
                    let early = important && date < originalDay && destination + source.remaining < 240
                    let improves = date != originalDay && load >= 240 && destination + source.remaining < load
                    if !early && !improves { continue }
                }
                guard let chosen = RecoverySlots.firstFit(a, z, source.remaining, occupied(reserved, source.key, policy.gap)) else { continue }
                let finish = chosen.addingMinutes(source.remaining)
                if start == chosen && end == finish { continue }
                offers.append(Offer(source: source, start: chosen, end: finish, reason: reason))
                reserved.append(Reservation(key: nil, start: chosen, end: finish, study: true))
                let chosenDay = StudyTime.studyDay(chosen)
                offeredWork[chosenDay, default: 0] += source.remaining
                found = true
                break
            }
            if !found {
                let why = policy.nightUntil != nil ? "입력한 취침 전 연속 시간 또는 공식 기한 여유가 없습니다." : "탐색 기간 안에 마감 전 연속 시간 또는 일일 목표 여유가 부족합니다."
                unplaced.append(Unplaced(title: source.title, reason: why, canExtend: policy.nightUntil == nil && source.cutoff > until && policy.extraWeeks < 52))
            }
        }
        return Result(offers: offers, unplaced: unplaced)
    }

    /// Non-mutating copy with offers applied.
    public static func preview(_ tasks: [TaskItem], _ offers: [Offer]) -> [TaskItem] {
        var copy = tasks
        for offer in offers {
            guard let i = copy.firstIndex(where: { $0.id == offer.source.task.id }) else { continue }
            if let step = offer.source.step {
                copy[i].updateStep(step.id) { s in
                    s.plannedDate = offer.start.startOfDay
                    s.plannedStart = Int(offer.start.timeOfDaySeconds)
                    s.plannedEnd = Int(offer.end.timeOfDaySeconds)
                }
            } else {
                copy[i].plannedDate = offer.start.startOfDay
                copy[i].startTime = offer.start
                copy[i].deadline = offer.end
            }
        }
        return copy
    }

    /// Re-validates offers against the current data. Returns nil when valid, otherwise the error.
    public static func validate(_ offers: [Offer], _ items: [TaskItem], _ blocks: [UnavailableBlock], now: Date, dailyGoal: Int, actual: (Date) -> Int,
                                liveTaskId: String?, liveEnd: Date?, policy options: Policy? = nil, goalFor: ((Date) -> Int)? = nil) -> String? {
        let policy = options ?? Policy()
        let tasks = items
        let sources = RecoveryPlanner.sources(tasks, includeLife: policy.manual)
        var work = WorkloadPlan.remaining(tasks)
        if offers.isEmpty || Set(offers.map { $0.source.key }).count != offers.count {
            return "선택한 일정이 없거나 중복됩니다."
        }
        let moving = Set(offers.map { $0.source.key })
        let latestEnd = offers.map(\.end).max() ?? now
        let reserveSources = policy.chain ? sources.filter { !moving.contains($0.key) } : sources
        var reserved = makeReserved(tasks, reserveSources, blocks, now, latestEnd, liveEnd)
        if policy.chain {
            work = work.filter { x in
                guard let t = x.parentTask else { return true }
                return !moving.contains(ScheduleConflicts.key(t.id, x.step?.id))
            }
        }
        var accepted: [Offer] = []
        for offer in offers {
            let old = offer.source
            let current = sources.first { $0.key == old.key }
            let window: Bool
            if let bed = policy.nightUntil {
                window = offer.end <= bed
            } else {
                window = offer.start >= offer.start.startOfDay.addingHours(6) && offer.end <= offer.start.startOfDay.addingHours(23)
            }
            var inProgress = false
            if !policy.chain && !policy.manual, let oldStart = old.startAt, let oldEnd = old.endAt, oldStart <= now && now < oldEnd {
                inProgress = true
            }
            let lengthOk = abs(offer.end.timeIntervalSince(offer.start) - Double(old.remaining) * 60) < 0.5
            let prepOk = old.preparation.map { offer.start.startOfDay >= $0.startOfDay } ?? true
            if current == nil || !(current?.sameSource(old) ?? false) || (current?.fixed ?? true) || isLive(old, liveTaskId) || inProgress
                || offer.start < now || offer.end <= offer.start || offer.end > old.cutoff || !lengthOk || !prepOk || !window {
                return old.title + " · 원본 일정 또는 시간이 변경됐습니다. 다시 계산하세요."
            }
            let clash = occupied(reserved, old.key, policy.gap).contains { RecoverySlots.overlaps(offer.start, offer.end, $0.0, $0.1) }
            let overBudget = !policy.manual && policy.nightUntil == nil && used(work, old, StudyTime.studyDay(offer.start), actual, accepted) + old.remaining > (goalFor?(StudyTime.studyDay(offer.start)) ?? dailyGoal)
            if clash || overBudget {
                return old.title + " · 예약/공부 불가 시간 또는 일일 목표와 충돌합니다. 다시 계산하세요."
            }
            reserved.append(Reservation(key: nil, start: offer.start, end: offer.end, study: true))
            accepted.append(offer)
        }
        return nil
    }
}

// MARK: - MovePlanner (일정 이동 · 시간 선택 §3.18)

public enum MovePlanner {
    public struct Check: Equatable {
        public var available: Bool
        public var reason: String
    }

    /// Whether `source` can be placed at `at` for `minutes`.
    public static func available(_ source: RecoveryPlanner.Source, _ at: Date, _ minutes: Int, now: Date, reservations: [CalendarSlot],
                                 unavailable: [AvailabilityOccurrences.Occurrence], rest: Bool, liveEnd: Date?, liveTaskId: String?, restMinutes: Int = 10) -> Check {
        if minutes <= 0 || minutes > 1020 { return Check(available: false, reason: "남은 시간 확인") }
        let end = at.addingMinutes(minutes)
        let gap = rest ? clamp(restMinutes, 0, 60) : 0
        if source.fixed || source.task.id == liveTaskId { return Check(available: false, reason: "고정 또는 집중 중") }
        if at < now { return Check(available: false, reason: "이미 지난 시각") }
        if at < at.startOfDay.addingHours(6) || end > at.startOfDay.addingHours(23) { return Check(available: false, reason: "06:00–23:00 범위") }
        if end > source.cutoff { return Check(available: false, reason: "마감 이후") }
        if let prep = source.preparation, at < prep.startOfDay { return Check(available: false, reason: "준비 시작 전") }
        if let live = liveEnd, at < live && end > now { return Check(available: false, reason: "집중 세션") }
        if let conflict = reservations.first(where: { $0.key != source.key && RecoverySlots.overlaps(at, end, $0.start.addingMinutes(-gap), $0.end.addingMinutes(gap)) }) {
            return Check(available: false, reason: conflict.title)
        }
        if let block = unavailable.first(where: { RecoverySlots.overlaps(at, end, $0.start, $0.end) }) {
            return Check(available: false, reason: block.title)
        }
        return Check(available: true, reason: "선택 가능")
    }

    /// When study ended later than planned, shift only the affected chain (all or nothing).
    public static func cascade(_ tasks: [TaskItem], _ unavailable: [UnavailableBlock], plannedEnd: Date, actualEnd: Date, now: Date, dailyGoal: Int,
                               credited: (Date) -> Int, liveTaskId: String?, liveEnd: Date?, rest: Bool) -> [RecoveryPlanner.Offer] {
        if actualEnd <= plannedEnd || actualEnd.startOfDay != plannedEnd.startOfDay { return [] }
        let gap = rest ? 10 : 0
        let candidates = RecoveryPlanner.sources(tasks).filter { s in
            guard !s.fixed, s.task.id != liveTaskId, s.remaining > 0, let a = s.startAt else { return false }
            return a >= plannedEnd && a.startOfDay == plannedEnd.startOfDay
        }
        let sources = candidates.enumerated().sorted { x, y in
            let a = x.element.startAt ?? .distantFuture
            let b = y.element.startAt ?? .distantFuture
            if a != b { return a < b }
            return x.offset < y.offset
        }.map { $0.element }
        if !sources.contains(where: { ($0.startAt ?? .distantFuture) < actualEnd }) { return [] }
        let sourceKeys = Set(sources.map(\.key))
        var reserved: [(Date, Date)] = ScheduleConflicts.slots(tasks).filter { !sourceKeys.contains($0.key) }.map { ($0.start.addingMinutes(-gap), $0.end.addingMinutes(gap)) }
        let until = TimetableGeometry.monday(now.startOfDay).addingDays(14)
        reserved.append(contentsOf: AvailabilityOccurrences.between(unavailable, now, until).map { ($0.start, $0.end) })
        if let live = liveEnd, live > now { reserved.append((now, live)) }
        var work: [Date: Int] = [:]
        for e in WorkloadPlan.remaining(tasks) {
            if let t = e.parentTask, sourceKeys.contains(ScheduleConflicts.key(t.id, e.step?.id)) { continue }
            work[e.date, default: 0] += e.minutes
        }
        var proposals: [RecoveryPlanner.Offer] = []
        var cursor = actualEnd.addingMinutes(gap)
        for source in sources {
            guard let old = source.startAt, let oldEnd = source.endAt else { continue }
            let lower = cursor > old ? cursor : old
            // Preserve an unaffected old slot rather than resizing it.
            if old >= cursor {
                reserved.append((old.addingMinutes(-gap), oldEnd.addingMinutes(gap)))
                work[StudyTime.studyDay(old), default: 0] += source.remaining
                cursor = oldEnd.addingMinutes(gap)
                continue
            }
            var chosen: Date?
            let stop = source.cutoff < until ? source.cutoff : until
            var day = lower.startOfDay
            while day < stop {
                var a = maxDate(day.addingHours(6), lower)
                let z = minDate(day.addingHours(23), stop)
                if let prep = source.preparation, a < prep.startOfDay { a = prep.startOfDay }
                if credited(day) + (work[day] ?? 0) + source.remaining <= dailyGoal {
                    chosen = RecoverySlots.firstFit(a, z, source.remaining, reserved)
                    if chosen != nil { break }
                }
                day = day.addingDays(1)
            }
            guard let start = chosen else { return [] }
            let end = start.addingMinutes(source.remaining)
            proposals.append(RecoveryPlanner.Offer(source: source, start: start, end: end, reason: "이전 공부 종료 지연"))
            reserved.append((start.addingMinutes(-gap), end.addingMinutes(gap)))
            work[StudyTime.studyDay(start), default: 0] += source.remaining
            cursor = end.addingMinutes(gap)
        }
        return proposals
    }
}

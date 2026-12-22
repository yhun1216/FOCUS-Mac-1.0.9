import Foundation

/// Each work interval becomes eligible at exactly the original comparison
/// boundary. Prefix sums handle different deadlines as well as identical ones.
public struct RiskDemandIndex {
    private var prefixAt: [Date] = []
    private var prefixTotal: [Int] = []
    private var firstDemand: [String: Date] = [:]

    public init(_ work: [PlanEntry], _ active: [TaskItem], _ due: (TaskItem) -> Date) {
        var entries: [(Date, Int)] = []
        for entry in work {
            guard let task = entry.parentTask else { continue }
            guard let at = RiskDemandIndex.eligibility(entry, task, due) else { continue }
            entries.append((at, entry.minutes))
            let key = ScheduleConflicts.key(task.id, entry.step?.id)
            if let previous = firstDemand[key] {
                if at < previous { firstDemand[key] = at }
            } else {
                firstDemand[key] = at
            }
        }
        // Legacy parent estimates are separate: their PlanEntry has no parent.
        for task in active where task.effectiveKind != TaskKinds.study {
            let steps = task.steps
            if !steps.isEmpty && steps.allSatisfy({ $0.effectiveEstimatedMinutes <= 0 }) && task.estimatedMinutes > 0 {
                entries.append((due(task), task.remainingEstimatedMinutes))
            }
        }
        let sorted = entries.enumerated().sorted { x, y in
            if x.element.0 != y.element.0 { return x.element.0 < y.element.0 }
            return x.offset < y.offset
        }.map { $0.element }
        var total = 0
        for e in sorted {
            total += e.1
            prefixAt.append(e.0)
            prefixTotal.append(total)
        }
    }

    /// Timed study counts when it starts strictly before the due time (start + ε ≤ due).
    static func eligibility(_ entry: PlanEntry, _ task: TaskItem, _ due: (TaskItem) -> Date) -> Date? {
        if task.effectiveKind != TaskKinds.study { return due(task) }
        if let start = entry.slotStart {
            return start.addingTimeInterval(0.001)
        }
        return entry.date.startOfDay
    }

    /// Minutes of work eligible by `due`.
    public func required(_ due: Date) -> Int {
        var low = 0
        var high = prefixAt.count
        while low < high {
            let middle = low + (high - low) / 2
            if prefixAt[middle] <= due {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low == 0 ? 0 : prefixTotal[low - 1]
    }

    public func includes(_ key: String, _ due: Date) -> Bool {
        guard let at = firstDemand[key] else { return false }
        return at <= due
    }
}

/// 마감 위험도: feasibility estimate, not a prediction of grades.
public enum FocusRisk {
    public struct Warning: Equatable {
        public var task: TaskItem
        /// 0 양호, 1 확인, 2 촉박, 3 위험.
        public var level: Int
        public var message: String
        public var required: Int?
        public var available: Int?
    }

    public static func hasMissingEstimate(_ task: TaskItem) -> Bool {
        if task.overallProgress >= 100 { return false }
        let steps = task.steps
        if steps.isEmpty {
            return StudyTime.effectiveEstimate(task) <= 0
        }
        return steps.contains { $0.effectiveProgress < 100 && $0.effectiveEstimatedMinutes <= 0 }
    }

    /// Personal goal when earlier than the official cutoff.
    static func due(_ task: TaskItem) -> Date {
        let d = WorkloadPlan.cutoff(task)
        if let goal = task.goalDeadline, goal < d { return goal }
        return d
    }

    static func capacity(blockedOn: (Date) -> [StudyAvailability.BlockSlice], slotsOn: (Date) -> [CalendarSlot], demand: RiskDemandIndex,
                         from: Date, to toIn: Date, dailyGoal: Int, actual: (Date) -> Int, useFullCapacity: Bool = false) -> Int {
        if toIn <= from { return 0 }
        let demandDue = toIn
        var to = toIn
        let limit = from.addingDays(90)
        if to > limit { to = limit }
        var total = 0
        var day = from.startOfDay
        while day < to {
            let start = maxDate(day.addingHours(6), from)
            let end = minDate(day.addingHours(23), to)
            if end > start {
                var intervals: [(Date, Date)] = blockedOn(day).map { (day.addingMinutes($0.start), day.addingMinutes($0.end)) }
                for s in slotsOn(day) where s.official || !demand.includes(s.key, demandDue) {
                    intervals.append((s.start, s.end))
                }
                let length = end.timeIntervalSince(start) / 60
                let free = Int(max(0, length - FocusMetrics.unionMinutes(intervals, start, end)).rounded(.down))
                let budget = max(0, dailyGoal - actual(day))
                total += useFullCapacity ? free : min(free, budget)
            }
            day = day.addingDays(1)
        }
        return total
    }

    /// Warnings with level > 0.
    public static func evaluate(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, dailyGoal: Int = 360, actual: ((Date) -> Int)? = nil, useFullCapacity: Bool = false) -> [Warning] {
        assess(tasks, blocks, now, dailyGoal: dailyGoal, actual: actual, useFullCapacity: useFullCapacity).filter { $0.level > 0 }
    }

    /// All exams/assignments/projects with a level (0–3) and message, worst first.
    public static func assess(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, dailyGoal: Int = 360, actual: ((Date) -> Int)? = nil, useFullCapacity: Bool = false) -> [Warning] {
        let actualSource = actual ?? { _ in 0 }
        var dayCredits: [Date: Int] = [:]
        func credit(_ day: Date) -> Int {
            if let v = dayCredits[day] { return v }
            let v = actualSource(day)
            dayCredits[day] = v
            return v
        }
        let active = tasks.filter { !$0.archived && !$0.isCompleted }
        let work = WorkloadPlan.remaining(active, calendar: true)
        let slots = ScheduleConflicts.slots(active)
        let fixedConflicts = ScheduleConflicts.fixedConflictingTasks(slots, blocks)
        let reservations = slots.filter { $0.official || $0.fixed || $0.kind == TaskKinds.life }
        let demand = RiskDemandIndex(work, active, due)
        var workByTask: [String: [PlanEntry]] = [:]
        for e in work {
            if let t = e.parentTask { workByTask[t.id, default: []].append(e) }
        }
        var dailyBlocks: [Date: [StudyAvailability.BlockSlice]] = [:]
        var dailySlots: [Date: [CalendarSlot]] = [:]
        var capacities: [Date: Int] = [:]
        func blocksOn(_ day: Date) -> [StudyAvailability.BlockSlice] {
            if let v = dailyBlocks[day] { return v }
            let v = StudyAvailability.slices(blocks, day)
            dailyBlocks[day] = v
            return v
        }
        func slotsOn(_ day: Date) -> [CalendarSlot] {
            if let v = dailySlots[day] { return v }
            let next = day.addingDays(1)
            let v = reservations.filter { $0.start < next && $0.end > day }
            dailySlots[day] = v
            return v
        }
        func available(_ dueDate: Date) -> Int {
            if let v = capacities[dueDate] { return v }
            let v = capacity(blockedOn: blocksOn, slotsOn: slotsOn, demand: demand, from: now, to: dueDate, dailyGoal: clamp(dailyGoal, 1, 1440), actual: credit, useFullCapacity: useFullCapacity)
            capacities[dueDate] = v
            return v
        }
        var warnings: [Warning] = []
        for task in active where task.effectiveKind != TaskKinds.study {
            let official = WorkloadPlan.cutoff(task)
            let dueDate = due(task)
            if official <= now {
                warnings.append(Warning(task: task, level: 3, message: "공식 기한 초과 · 완료 여부를 확인하세요.", required: nil, available: nil))
                continue
            }
            let progress = task.overallProgress
            if progress >= 100 {
                if official <= now.addingDays(3) {
                    warnings.append(Warning(task: task, level: 1, message: "마감 임박 · 완료 여부 확인", required: nil, available: nil))
                }
                continue
            }
            if dueDate > now.addingDays(90) { continue }
            if dueDate <= now && progress < 100 {
                warnings.append(Warning(task: task, level: 3, message: "개인 목표 마감 초과 · 공식 기한은 유지됩니다.", required: nil, available: nil))
                continue
            }
            let required = demand.required(dueDate)
            let avail = available(dueDate)
            let scheduledLate = (workByTask[task.id] ?? []).contains { e in
                if let end = e.slotEnd { return end > dueDate }
                return e.date > dueDate.startOfDay
            }
            let fixedConflict = fixedConflicts.contains(task.id)
            let missing = hasMissingEstimate(task)
            let level: Int
            if scheduledLate || fixedConflict || required > avail {
                level = 3
            } else if (required > 0 && Double(required) >= Double(avail) * 0.8) || (missing && dueDate <= now.addingDays(7)) {
                level = 2
            } else if dueDate <= now.addingDays(3) {
                level = 1
            } else {
                level = 0
            }
            let message: String
            if scheduledLate {
                message = "세부 공부 계획이 마감 시각을 넘습니다."
            } else if fixedConflict {
                message = "고정 공부 계획에 시간이 겹칩니다."
            } else if required > avail {
                message = "마감 전 공부 가능 시간이 부족합니다."
            } else if missing {
                message = "남은 공부시간 미설정 · 예상시간을 입력하세요."
            } else if level == 2 {
                message = "마감 전 가용 공부 시간의 80% 이상이 필요합니다."
            } else if progress == 100 {
                message = "마감 임박 · 완료 여부 확인"
            } else {
                message = "\(StudyTime.dday(dueDate, now)) · 진행률 \(progress)%"
            }
            warnings.append(Warning(task: task, level: level, message: message, required: required, available: avail))
        }
        return warnings.enumerated().sorted { x, y in
            if x.element.level != y.element.level { return x.element.level > y.element.level }
            let dx = due(x.element.task)
            let dy = due(y.element.task)
            if dx != dy { return dx < dy }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Badge label of a level.
    public static func levelLabel(_ level: Int) -> String {
        switch level {
        case 3: return "위험"
        case 2: return "촉박"
        case 1: return "확인"
        default: return "양호"
        }
    }
}

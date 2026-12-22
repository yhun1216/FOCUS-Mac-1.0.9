import Foundation

/// A plan entry is counted on exactly one day. Parent estimates are never
/// counted in addition to estimated checklist steps.
public struct PlanEntry: Equatable {
    public var date: Date
    public var title: String
    public var minutes: Int
    public var isLegacy: Bool
    public var isUnscheduled: Bool
    public var isOvernight: Bool
    public var slotStart: Date?
    public var slotEnd: Date?
    /// nil for legacy "기존 총 예상" rows.
    public var parentTask: TaskItem?
    public var step: TaskStep?

    public init(date: Date, title: String, minutes: Int, isLegacy: Bool = false, isUnscheduled: Bool = false, isOvernight: Bool = false, slotStart: Date? = nil, slotEnd: Date? = nil, parentTask: TaskItem? = nil, step: TaskStep? = nil) {
        self.date = date
        self.title = title
        self.minutes = minutes
        self.isLegacy = isLegacy
        self.isUnscheduled = isUnscheduled
        self.isOvernight = isOvernight
        self.slotStart = slotStart
        self.slotEnd = slotEnd
        self.parentTask = parentTask
        self.step = step
    }

    /// ScheduleConflicts.Key of the source, or nil for legacy rows.
    public var sourceKey: String? {
        guard let t = parentTask else { return nil }
        return ScheduleConflicts.key(t.id, step?.id)
    }
}

public enum WorkloadPlan {
    public static func defaultDay(_ task: TaskItem) -> Date {
        (task.plannedDate ?? task.goalDeadline ?? task.startTime ?? task.deadline).startOfDay
    }

    public static func project(_ task: TaskItem, _ step: TaskStep?, _ dayIn: Date, _ percent: Int, edit: StudyTimeEdit? = nil, calendar: Bool = false) -> [PlanEntry] {
        if percent >= 100 { return [] }
        let day = dayIn.startOfDay
        let estimated = edit?.minutes ?? StudyTime.effectiveEstimate(task, step)
        let times = StudyTime.times(task, step)
        let start = edit != nil ? edit?.start : times.0
        let end = edit != nil ? edit?.end : times.1
        let overnight = StudyTime.isOvernight(start, end) || StudyTime.startStudyDay(day, start, end) != day || StudyTime.reportDay(day, start, end) != day
        let remaining = TaskItem.remaining(estimated, percent)
        let slices = calendar ? StudyTime.allocateCalendar(day, start, end, estimated, remaining) : StudyTime.allocate(day, start, end, estimated, remaining)
        var result: [PlanEntry] = []
        for slice in slices {
            if overnight && slice.minutes == 0 && estimated > 0 { continue }
            var title = step == nil ? task.title : task.title + " · " + (step?.title ?? "")
            if slice.day != day {
                title += " · " + Fmt.md.string(from: day) + " 시작"
            }
            result.append(PlanEntry(date: slice.day, title: title, minutes: slice.minutes,
                                    isUnscheduled: step != nil && step?.plannedDate == nil,
                                    isOvernight: overnight, slotStart: slice.startAt, slotEnd: slice.endAt,
                                    parentTask: task, step: step))
        }
        return result
    }

    /// Remaining study workload of every unfinished, counted task.
    public static func remaining(_ tasks: [TaskItem], calendar: Bool = false) -> [PlanEntry] {
        var result: [PlanEntry] = []
        for task in tasks where task.countsAsStudy && !task.isCompleted && !task.archived {
            let fallback = defaultDay(task)
            let steps = task.steps
            if steps.isEmpty {
                result.append(contentsOf: project(task, nil, fallback, task.overallProgress, calendar: calendar))
                continue
            }
            let legacy = steps.allSatisfy { $0.effectiveEstimatedMinutes <= 0 } && task.estimatedMinutes > 0
            for step in steps where step.effectiveProgress < 100 {
                result.append(contentsOf: project(task, step, step.plannedDate?.startOfDay ?? fallback, step.effectiveProgress, calendar: calendar))
            }
            if legacy && steps.contains(where: { $0.effectiveProgress < 100 }) {
                result.append(PlanEntry(date: fallback, title: task.title + " · 기존 총 예상 (미배정)", minutes: task.remainingEstimatedMinutes, isLegacy: true, isUnscheduled: true))
            }
        }
        return result
    }

    public static func minutesOn(_ tasks: [TaskItem], _ day: Date) -> Int {
        let d = day.startOfDay
        return remaining(tasks).filter { $0.date == d }.reduce(0) { $0 + $1.minutes }
    }

    public static func calendarMinutesOn(_ tasks: [TaskItem], _ day: Date) -> Int {
        let d = day.startOfDay
        return remaining(tasks, calendar: true).filter { $0.date == d }.reduce(0) { $0 + $1.minutes }
    }

    /// "N분" / "N시간" / "N시간 M분".
    public static func duration(_ minutesIn: Int) -> String {
        let minutes = max(0, minutesIn)
        if minutes < 60 { return "\(minutes)분" }
        return minutes % 60 == 0 ? "\(minutes / 60)시간" : "\(minutes / 60)시간 \(minutes % 60)분"
    }

    public static func loadLevel(_ minutes: Int) -> String {
        minutes >= 420 ? "매우 많음" : minutes >= 240 ? "많음" : minutes > 120 ? "보통" : "적음"
    }

    public struct MoveSuggestion: Equatable {
        public var from: Date
        public var to: Date
        public var title: String
        public var minutes: Int
        public var sourceBefore: Int
        public var sourceAfter: Int
        public var destinationBefore: Int
        public var destinationAfter: Int
        public var task: TaskItem
        public var step: TaskStep?
        public var isEarly: Bool
    }

    /// Official cutoff: exam start (when set), otherwise the deadline.
    public static func cutoff(_ task: TaskItem) -> Date {
        if task.effectiveKind == TaskKinds.exam, let start = task.startTime {
            return start
        }
        return task.deadline
    }

    static func canMove(_ entry: PlanEntry, _ destination: Date, _ today: Date) -> Bool {
        guard let task = entry.parentTask else { return false }
        if entry.isUnscheduled || entry.isOvernight || entry.minutes <= 0 || task.isCompleted || task.archived || ScheduleConflicts.fixed(task, entry.step) {
            return false
        }
        if let step = entry.step, step.effectiveProgress >= 100 { return false }
        if entry.step == nil && (!task.steps.isEmpty || task.overallProgress >= 100 || task.effectiveKind == TaskKinds.study) {
            return false
        }
        if let prep = task.preparationDate, destination < prep.startOfDay { return false }
        var limit = cutoff(task)
        if let goal = task.goalDeadline, goal < limit { limit = goal }
        return destination >= today && destination < limit.startOfDay
    }

    static func fitsClock(_ entry: PlanEntry, _ destination: Date, _ now: Date, _ blocks: [UnavailableBlock], _ items: [PlanEntry], _ tasks: [TaskItem]) -> Bool {
        guard let step = entry.step, let start = step.plannedStart, let end = step.plannedEnd else { return true }
        let proposedStart = destination.startOfDay.adding(seconds: start)
        let proposedEnd = StudyTime.endAt(destination, start, end)
        if proposedStart < now { return false }
        if let parent = entry.parentTask {
            var limit = cutoff(parent)
            if let goal = parent.goalDeadline, goal < limit { limit = goal }
            if proposedEnd > limit { return false }
        }
        if StudyTime.conflicts(blocks, destination, start, end) { return false }
        for t in tasks where t.effectiveKind == TaskKinds.exam && !t.archived {
            if let s = t.startTime, t.deadline > s, RecoverySlots.overlaps(proposedStart, proposedEnd, s, t.deadline) {
                return false
            }
        }
        for other in items where other.minutes > 0 && other.parentTask != nil {
            if other.parentTask?.id == entry.parentTask?.id && other.step?.id == entry.step?.id { continue }
            if let a = other.slotStart, let b = other.slotEnd, RecoverySlots.overlaps(proposedStart, proposedEnd, a, b) {
                return false
            }
        }
        return true
    }

    static func earlyUseful(_ entry: PlanEntry, _ destination: Date, _ source: Int, _ dest: Int, _ capacity: Int, _ today: Date) -> Bool {
        guard let task = entry.parentTask else { return false }
        if task.effectiveKind == TaskKinds.study || destination >= entry.date || dest >= source { return false }
        let daysToDeadline = today.daysUntil(cutoff(task))
        let important = TaskPriority.important(task.priority) || (task.priority != "낮음" && daysToDeadline <= 7)
        return important && dest + entry.minutes <= capacity && dest + entry.minutes < 240
    }

    static func improves(_ source: Int, _ destination: Int, _ moved: Int, _ sourceCapacity: Int, _ destinationCapacity: Int) -> Bool {
        (source >= 240 || source > sourceCapacity) && destination < 240
            && moved > 0 && moved <= source && destination + moved <= destinationCapacity
            && destination + moved < 420 && (destination + moved < source || source > sourceCapacity)
    }

    private struct Candidate {
        var source: Date
        var destination: Date
        var entryIndex: Int
        var afterSource: Int
        var afterDestination: Int
        var early: Bool
        var rank: Int
        var overload: Int
        var sourceTotal: Int
        var destBusy: Bool
        var peak: Int
        var spare: Int
        var destTotal: Int
        var distance: Int

        /// LINQ orderby of WorkloadPlan.Suggestions; true when self sorts first.
        func before(_ o: Candidate) -> Bool {
            if early != o.early { return early }
            if rank != o.rank { return rank > o.rank }
            if overload != o.overload { return overload > o.overload }
            if sourceTotal != o.sourceTotal { return sourceTotal > o.sourceTotal }
            if destBusy != o.destBusy { return !destBusy }
            if peak != o.peak { return peak < o.peak }
            if spare != o.spare { return spare > o.spare }
            if destTotal != o.destTotal { return destTotal < o.destTotal }
            if distance != o.distance { return distance < o.distance }
            if destination != o.destination { return destination < o.destination }
            return false
        }
    }

    /// Each card is an independently applicable option (주간 학업 부하 recommendations).
    public static func suggestions(_ entries: [PlanEntry], weekStart: Date, now: Date, blocks: [UnavailableBlock], tasks tasksIn: [TaskItem]? = nil) -> [MoveSuggestion] {
        let allItems = entries
        var tasks: [TaskItem] = []
        if let tasksIn {
            tasks = tasksIn
        } else {
            var seen = Set<String>()
            for e in allItems {
                if let t = e.parentTask, !seen.contains(t.id) {
                    seen.insert(t.id)
                    tasks.append(t)
                }
            }
        }
        let days = (0..<7).map { weekStart.startOfDay.addingDays($0) }
        let daySet = Set(days)
        let items = allItems.filter { daySet.contains($0.date.startOfDay) }
        var totals: [Date: Int] = [:]
        var capacities: [Date: Int] = [:]
        for d in days {
            totals[d] = items.filter { $0.date.startOfDay == d }.reduce(0) { $0 + $1.minutes }
            capacities[d] = StudyAvailability.availableMinutes(blocks, d, now)
        }
        var suggestions: [MoveSuggestion] = []
        var used = Set<Int>()
        let today = StudyTime.studyDay(now)
        for _ in 0..<5 {
            var best: Candidate?
            for source in days where source >= today {
                for (index, entry) in items.enumerated() {
                    if entry.date.startOfDay != source || used.contains(index) || entry.parentTask == nil { continue }
                    for destination in days where destination != source {
                        if !canMove(entry, destination, today) { continue }
                        if !fitsClock(entry, destination, now, blocks, allItems, tasks) { continue }
                        let sourceTotal = totals[source] ?? 0
                        let destTotal = totals[destination] ?? 0
                        let early = earlyUseful(entry, destination, sourceTotal, destTotal, capacities[destination] ?? 0, today)
                        if !early && !improves(sourceTotal, destTotal, entry.minutes, capacities[source] ?? 0, capacities[destination] ?? 0) {
                            continue
                        }
                        let afterSource = sourceTotal - entry.minutes
                        let afterDestination = destTotal + entry.minutes
                        let candidate = Candidate(
                            source: source, destination: destination, entryIndex: index,
                            afterSource: afterSource, afterDestination: afterDestination, early: early,
                            rank: TaskPriority.rank(entry.parentTask?.priority),
                            overload: max(0, sourceTotal - (capacities[source] ?? 0)),
                            sourceTotal: sourceTotal, destBusy: afterDestination >= 240,
                            peak: max(afterSource, afterDestination),
                            spare: (capacities[destination] ?? 0) - afterDestination,
                            destTotal: destTotal, distance: abs(source.daysUntil(destination)))
                        if let b = best {
                            if candidate.before(b) { best = candidate }
                        } else {
                            best = candidate
                        }
                    }
                }
            }
            guard let p = best, let task = items[p.entryIndex].parentTask else { break }
            let entry = items[p.entryIndex]
            suggestions.append(MoveSuggestion(from: p.source, to: p.destination, title: entry.title, minutes: entry.minutes,
                                              sourceBefore: totals[p.source] ?? 0, sourceAfter: p.afterSource,
                                              destinationBefore: totals[p.destination] ?? 0, destinationAfter: p.afterDestination,
                                              task: task, step: entry.step, isEarly: p.early))
            used.insert(p.entryIndex)
        }
        return suggestions
    }

    public static func canApply(_ move: MoveSuggestion, _ tasks: [TaskItem], _ now: Date, _ blocks: [UnavailableBlock]) -> Bool {
        let entries = remaining(tasks)
        guard let current = entries.first(where: { $0.parentTask?.id == move.task.id && $0.step?.id == move.step?.id && $0.parentTask != nil }) else {
            return false
        }
        let today = StudyTime.studyDay(now)
        if current.date != move.from || current.minutes != move.minutes || move.from < today || move.to == move.from
            || !canMove(current, move.to, today) || !fitsClock(current, move.to, now, blocks, entries, tasks) {
            return false
        }
        let source = entries.filter { $0.date == move.from }.reduce(0) { $0 + $1.minutes }
        let destination = entries.filter { $0.date == move.to }.reduce(0) { $0 + $1.minutes }
        let destinationCapacity = StudyAvailability.availableMinutes(blocks, move.to, now)
        return earlyUseful(current, move.to, source, destination, destinationCapacity, today)
            || improves(source, destination, current.minutes, StudyAvailability.availableMinutes(blocks, move.from, now), destinationCapacity)
    }
}

public enum StudyCapacity {
    /// Theme key for a day's load: UrgencyRed / RiskAmber / UrgencyGreen.
    public static func loadInk(_ prefs: Preferences, _ day: Date, _ load: Int, _ reservations: [CalendarSlot]) -> String {
        let d = day.startOfDay
        let start = d.addingHours(6)
        let end = d.addingHours(23)
        var intervals: [(Date, Date)] = StudyAvailability.slices(prefs.effectiveBlocks, d).map { (d.addingMinutes($0.start), d.addingMinutes($0.end)) }
        for s in reservations where s.official || s.kind == TaskKinds.life {
            intervals.append((s.start, s.end))
        }
        let total = end.timeIntervalSince(start) / 60
        let available = Int(max(0, (total - StudyMath.unionMinutes(intervals, start, end)).rounded(.down)))
        let capacity = min(prefs.goalFor(day), available)
        if load > capacity { return "UrgencyRed" }
        if load > 0 && Double(load) >= Double(capacity) * 0.8 { return "RiskAmber" }
        return "UrgencyGreen"
    }
}

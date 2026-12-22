import Foundation

/// Data of "오늘 공부 종료 · 내일 브리핑" (§3.11, ExtraWindows.StudyReview).
/// Every visible line is pre-formatted with the Windows wording.
public struct StudyReview {
    public struct MovedGroup: Equatable {
        public var title: String
        /// "누적 {n}번 미룸!" (or "누적 " when the manual count is 0).
        public var badge: String
        /// "MM.dd → MM.dd · 이동할 때 {p}% 완료[ (이전 기록)]"
        public var lines: [String]
    }

    public struct UrgentRow: Equatable {
        public var task: TaskItem
        /// "{기한 도달/초과|D-Day|D-n} · {kind} · {priority} · {title}"
        public var headline: String
        /// "MM.dd HH:mm · 진행률 {p}% · 남은 {d}"
        public var detail: String
    }

    public var today: Date
    public var tomorrow: Date
    /// "MM.dd E 오늘 공부 요약"
    public var title: String
    public let subtitle = "공부일 기준: 오전 6시 ~ 다음 날 오전 6시"

    // Grade card (only when a closed result exists).
    public var result: FocusDayResult?
    /// "{grade}  ·  {score}/100" or "자료 없음".
    public var gradeText: String?
    /// "총 공부시간 {d} · 목표 {d}" (older: "실제 기록 시간 (이전 방식) …").
    public var actualLine: String?
    public var explanation: String?

    // Review card.
    public var mood: String
    /// ErrorInk when true.
    public var moodWarning: Bool
    public var summary: String
    public var ratio: Double
    /// Battery colour hex: #57A97D / #D79B4A / #D36B74 (only when goals exist).
    public var ratioColor: String?
    public var plannedLine: String
    public var creditedLine: String
    public let footnote = "진척 환산 = 예상시간 × 완료한 비율."
    /// Expander "오늘 목표 상세": (text, done).
    public var goalLines: [(text: String, done: Bool)]

    // Postponed card.
    public var movedHeader: String
    public var movedCount: Int
    public var movedGroups: [MovedGroup]
    /// "오늘 미룬 공부가 없어요. 계획을 잘 지켰네요!" or nil.
    public var movedEmpty: String?
    /// Shown when ≥ 2 moved.
    public var reprimand: String?

    // Tomorrow.
    public var tomorrowHeading: String
    public var tomorrowSummary: String
    public var tomorrowOver: Bool
    public var tomorrowCapacity: Int
    public var tomorrowLoad: Int
    /// "공부 불가  HH:mm–HH:mm  {title}"
    public var blockLines: [String]
    /// "{title} · {d | 시간 미정}"
    public var entryLines: [String]
    public var tomorrowEmpty: String?

    public let urgentHeading = "임박한 시험 · 과제 · 프로젝트"
    public var urgent: [UrgentRow]
    public var urgentEmpty: String?

    public static func build(history: [TaskItem], prefs: Preferences, now: Date) -> StudyReview {
        let today = StudyTime.studyDay(now)
        let tomorrow = today.addingDays(1)
        let study = history.filter(\.countsAsStudy)
        var goals: [DailyStudyGoal] = []
        for t in study {
            for g in t.dailyGoals where g.day.startOfDay == today && g.closed && !g.creditOnly {
                goals.append(g)
            }
        }
        let done = goals.filter { $0.current >= 100 }.count
        var todayMoves: [(task: TaskItem, event: PostponementEvent)] = []
        for t in history {
            for e in t.postponements where PostponementLog.isManual(e) && PostponementLog.eventDay(e) == today {
                todayMoves.append((t, e))
            }
        }
        var groupOrder: [String] = []
        var groups: [String: [(task: TaskItem, event: PostponementEvent)]] = [:]
        for m in todayMoves {
            let key = m.task.id + "\u{1}" + (m.event.stepId ?? "\u{0}")
            if groups[key] == nil { groupOrder.append(key) }
            groups[key, default: []].append(m)
        }
        groupOrder.sort { a, b in
            let ma = groups[a]?.map { $0.event.recordedAt }.min() ?? .distantFuture
            let mb = groups[b]?.map { $0.event.recordedAt }.min() ?? .distantFuture
            return ma < mb
        }
        let moved = groupOrder.count
        let planned = goals.reduce(0.0) { $0 + $1.planned }
        let gained = goals.reduce(0.0) { $0 + $1.planned * $1.completion }
        var ratio = 0.0
        if !goals.isEmpty {
            if planned > 0 && goals.allSatisfy({ $0.estimatedMinutes > 0 }) {
                ratio = clampD(gained / planned, 0, 1)
            } else {
                ratio = goals.reduce(0.0) { $0 + $1.completion } / Double(goals.count)
            }
        }
        let percentage = roundEven(ratio * 100)
        let closedResult = prefs.dayResults.first { $0.day.startOfDay == today }
        var gradeText: String?
        var actualLine: String?
        var explanation: String?
        if let closedResult {
            gradeText = closedResult.total > 0 || closedResult.actual > 0 ? "\(FocusMetrics.grade(closedResult.score))  ·  \(closedResult.score)/100" : "자료 없음"
            actualLine = (closedResult.scoreVersion >= 3 ? "총 공부시간" : "실제 기록 시간 (이전 방식)") + " \(WorkloadPlan.duration(closedResult.actual)) · 목표 \(WorkloadPlan.duration(closedResult.goal))"
            explanation = FocusMetrics.scoreExplanation(closedResult.scoreVersion)
        }
        let mood: String
        if !prefs.coachEnabled {
            mood = "공부 피드백이 꺼져 있습니다."
        } else if let closedResult {
            mood = FocusMetrics.displayMessage(closedResult, prefs)
        } else {
            mood = CoachMessages.choose(ratio)
        }
        let moodWarning = (ratio < 0.7 || done * 2 < goals.count) && !goals.isEmpty
        let summary = goals.isEmpty ? "오늘 목표 없음" : "목표 진척 \(percentage)% · 완전 완료 \(done)/\(goals.count) · 미완료 \(goals.count - done)개 · 미룬 작업 \(moved)개 · 오늘 마감 체크 \(goals.filter(\.closed).count)/\(goals.count)"
        var ratioColor: String?
        if !goals.isEmpty {
            ratioColor = ratio >= 0.7 ? "#57A97D" : ratio >= 0.4 ? "#D79B4A" : "#D36B74"
        }
        let plannedLine = "목표 예상 \(WorkloadPlan.duration(roundEven(planned))) · 진척 환산 \(WorkloadPlan.duration(roundEven(gained)))"
        let creditedLine = "총 공부시간 \(WorkloadPlan.duration(StudyJournal.credited(history, today)))"
        let sortedGoals = goals.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            let ad = a.current >= 100
            let bd = b.current >= 100
            if ad != bd { return !ad }
            if a.title != b.title { return a.title < b.title }
            return x.offset < y.offset
        }.map { $0.element }
        var goalLines: [(text: String, done: Bool)] = []
        for goal in sortedGoals {
            let state = goal.current >= 100 ? "완료" : goal.moved ? "미룸" : "미완료"
            var text = "\(state)  ·  \(goal.title)\(goal.sliceWholeEstimate != nil ? " (해당 공부일 분량)" : "")  ·  \(goal.baseline)% → \(goal.current)%"
            if let nextDay = goal.movedTo { text += " · \(Fmt.md.string(from: nextDay))로 이동" }
            if goal.closed { text += " · ✓ 오늘 마감" }
            goalLines.append((text: text, done: goal.current >= 100))
        }
        var movedGroups: [MovedGroup] = []
        for key in groupOrder {
            guard let list = groups[key], let first = list.first else { continue }
            let lines = list.sorted { $0.event.recordedAt < $1.event.recordedAt }.map { item -> String in
                let e = item.event
                return "\(Fmt.md.string(from: e.from)) → \(Fmt.md.string(from: e.to)) · 이동할 때 \(e.percent)% 완료" + (e.imported ? " (이전 기록)" : "")
            }
            movedGroups.append(MovedGroup(title: first.event.title, badge: "누적 " + PostponementLog.badge(PostponementLog.count(first.task, first.event.stepId)), lines: lines))
        }
        let active = history.filter { !$0.archived }
        let next = WorkloadPlan.remaining(active).filter { $0.date == tomorrow }
        let total = next.reduce(0) { $0 + $1.minutes }
        let capacity = StudyAvailability.availableMinutes(prefs.effectiveBlocks, tomorrow, now)
        let blockLines = StudyAvailability.studySlices(prefs.effectiveBlocks, tomorrow).map {
            "공부 불가  \(StudyAvailability.studyClock($0.start))–\(StudyAvailability.studyClock($0.end))  \($0.title)"
        }
        let orderedNext = next.enumerated().sorted { x, y in
            let ra = TaskPriority.rank(x.element.parentTask?.priority)
            let rb = TaskPriority.rank(y.element.parentTask?.priority)
            if ra != rb { return ra > rb }
            let ca = x.element.parentTask.map { WorkloadPlan.cutoff($0) } ?? .distantFuture
            let cb = y.element.parentTask.map { WorkloadPlan.cutoff($0) } ?? .distantFuture
            if ca != cb { return ca < cb }
            return x.offset < y.offset
        }.map { $0.element }
        let entryLines = orderedNext.map { "\($0.title) · \($0.minutes > 0 ? WorkloadPlan.duration($0.minutes) : "시간 미정")" }
        let urgentTasks = active.filter { t in
            let due = WorkloadPlan.cutoff(t)
            return !t.isCompleted && t.effectiveKind != TaskKinds.study && (due <= now.addingDays(3) || (TaskPriority.important(t.priority) && due <= now.addingDays(7)))
        }.enumerated().sorted { x, y in
            let ca = WorkloadPlan.cutoff(x.element)
            let cb = WorkloadPlan.cutoff(y.element)
            if ca != cb { return ca < cb }
            let ra = TaskPriority.rank(x.element.priority)
            let rb = TaskPriority.rank(y.element.priority)
            if ra != rb { return ra > rb }
            return x.offset < y.offset
        }.map { $0.element }
        let urgent = urgentTasks.map { t -> UrgentRow in
            let due = WorkloadPlan.cutoff(t)
            let days = today.daysUntil(due)
            let label = due < now ? "기한 도달/초과" : days == 0 ? "D-Day" : "D-\(days)"
            return UrgentRow(task: t, headline: "\(label) · \(t.effectiveKind) · \(TaskPriority.display(t.priority)) · \(t.title)",
                             detail: "\(Fmt.monthDayTime.string(from: due)) · 진행률 \(t.overallProgress)% · 남은 \(WorkloadPlan.duration(t.remainingEstimatedMinutes))")
        }
        return StudyReview(
            today: today, tomorrow: tomorrow, title: "\(Fmt.mdWeekday.string(from: today)) 오늘 공부 요약",
            result: closedResult, gradeText: gradeText, actualLine: actualLine, explanation: explanation,
            mood: mood, moodWarning: moodWarning, summary: summary, ratio: ratio, ratioColor: ratioColor,
            plannedLine: plannedLine, creditedLine: creditedLine, goalLines: goalLines,
            movedHeader: "오늘 미룬 공부 \(moved)개 · 총 \(todayMoves.count)회", movedCount: moved, movedGroups: movedGroups,
            movedEmpty: moved == 0 ? "오늘 미룬 공부가 없어요. 계획을 잘 지켰네요!" : nil,
            reprimand: moved >= 2 ? "오늘 미룬 계획 \(moved)개. 내일 배치 가능한 시간을 먼저 확인하고 중요도를 정하세요." : nil,
            tomorrowHeading: "\(Fmt.mdWeekday.string(from: tomorrow)) 내일 스케줄",
            tomorrowSummary: "예상 \(WorkloadPlan.duration(total)) · 공부 가능 \(WorkloadPlan.duration(capacity)) · \(next.count)개",
            tomorrowOver: total > capacity, tomorrowCapacity: capacity, tomorrowLoad: total,
            blockLines: blockLines, entryLines: entryLines, tomorrowEmpty: next.isEmpty ? "내일 예정된 공부가 없어요." : nil,
            urgent: urgent, urgentEmpty: urgent.isEmpty ? "당장 임박한 마감 일정은 없어요." : nil)
    }
}

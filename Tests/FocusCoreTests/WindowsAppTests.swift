import XCTest
@testable import FocusCore

/// Ports of tests/FocusApp.Tests/Program.cs (in-memory logic only; WPF parts omitted).
final class WindowsAppTests: XCTestCase {
    // MARK: Builders

    func local(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y
        c.month = mo
        c.day = d
        c.hour = h
        c.minute = mi
        return DotNetDate.calendar.date(from: c)!
    }

    lazy var monday = local(2026, 12, 21)
    lazy var now = monday.addingHours(9)

    func makeTask(_ id: String, _ kind: String, title: String = "", planned: Date? = nil, start: Date? = nil, deadline: Date? = nil,
                  est: Int = 0, progress: Int = 0, subject: String = "", steps: [TaskStep] = [], isLife: Bool = false,
                  completed: Bool = false, archived: Bool = false, fixed: Bool = false, priority: String = "보통",
                  goal: Date? = nil, category: String = "") -> TaskItem {
        var t = TaskItem.make(kind: kind, title: title, now: deadline ?? monday)
        t.id = id
        t.createdAt = nil
        t.category = category
        t.plannedDate = planned
        t.startTime = start
        if let deadline { t.deadline = deadline }
        t.estimatedMinutes = est
        t.progressPercent = progress
        t.subject = subject
        t.steps = steps
        t.isLife = isLife
        t.isCompleted = completed
        t.archived = archived
        t.scheduleFixed = fixed
        t.priority = priority
        t.goalDeadline = goal
        t.hasDeadline = TaskKinds.deadlineOnly(kind)
        return t
    }

    func makeStep(_ id: String, _ title: String, planned: Date?, start: Double? = nil, end: Double? = nil, est: Int = 0, progress: Int = 0) -> TaskStep {
        var s = TaskStep(title: title, estimatedMinutes: est)
        s.id = id
        s.plannedDate = planned
        s.plannedStart = start.map { Int($0 * 3600) }
        s.plannedEnd = end.map { Int($0 * 3600) }
        s.progressPercent = progress
        return s
    }

    func goal(_ day: Date, est: Int = 0, baseline: Int = 0, current: Int = 0) -> DailyStudyGoal {
        DailyStudyGoal(day: day, stepId: nil, title: "", baseline: baseline, current: current, estimatedMinutes: est)
    }

    func zero(_ day: Date) -> Int { 0 }

    // MARK: V135 life classification

    func testV135LifeItems() {
        let day = monday
        let at = day.addingHours(9)
        let life = makeTask("life", TaskKinds.study, title: "은행가기", planned: day, start: at, deadline: at.addingHours(1), est: 60, subject: "물리학", isLife: true)
        let study = makeTask("study", TaskKinds.study, title: "물리학 예습", planned: day, start: at.addingHours(1), deadline: at.addingHours(2), est: 60, subject: "물리학")
        var items = [life, study]
        StudyJournal.observe(&items, at, captureCredit: true)
        XCTAssertEqual(items[0].effectiveKind, TaskKinds.study)
        XCTAssertEqual(items[0].displayKind, TaskKinds.life)
        XCTAssertTrue(items[0].dailyGoals.isEmpty)
        XCTAssertEqual(WorkloadPlan.minutesOn(items, day), 60)
        XCTAssertTrue(ScheduleConflicts.slots(items).contains { $0.kind == TaskKinds.life })
        XCTAssertFalse(RecoveryPlanner.sources(items).contains { $0.task.id == "life" })
        XCTAssertTrue(RecoveryPlanner.sources(items, includeLife: true).contains { $0.task.id == "life" })
        XCTAssertNil(AcademicAssistant.recommend(items, [], at))
        items[1].setCompletionState(true, now: at)
        items[0].setCompletionState(true, now: at)
        StudyJournal.observe(&items, at)
        XCTAssertEqual(StudyJournal.credited(items, day), 60)
        XCTAssertEqual(StudyPlanRow.todayCounts(items, day).done, 2)
        XCTAssertEqual(StudyPlanRow.todayCounts(items, day).total, 2)
        XCTAssertEqual(FocusMetrics.calculateResult(items, day, 60, 360, creditBased: true).total, 1)
        XCTAssertEqual(SubjectStudyTotals.aggregate(items, from: day, to: day)["물리학"], 60)
        items[1].setCompletionState(false, now: at)
        StudyJournal.observe(&items, at)
        XCTAssertEqual(StudyJournal.credited(items, day), 0)
        XCTAssertEqual(StudyPlanRow.todayCounts(items, day).done, 1)
        XCTAssertEqual(StudyPlanRow.todayCounts(items, day).total, 2)
        XCTAssertEqual(LifeClassification.suggest(items, "은행가기"), true)
        XCTAssertEqual(LifeClassification.suggest(items, "물리학 예습"), false)
    }

    // MARK: V134 study-day projection

    func testV134StudyDayProjection() {
        let day = monday
        let early = makeTask("early", TaskKinds.study, planned: day, start: day.addingHours(1), deadline: day.addingHours(2), est: 60)
        let later = makeTask("later", TaskKinds.study, planned: day, start: day.addingHours(13.5), deadline: day.addingHours(14.5), est: 60)
        let items = [early, later]
        let at = day.addingHours(1)
        XCTAssertTrue(ScheduleScope.widgetMatches(early, at, todayOnly: true))
        XCTAssertFalse(ScheduleScope.widgetMatches(later, at, todayOnly: true))
        XCTAssertEqual(ScheduleScope.tomorrowPreview(items, at, todayOnly: true).map { $0.task.id }, ["later"])
        XCTAssertEqual(StudyPlanRow.todayCounts(items, StudyTime.studyDay(at)).total, 1)
        XCTAssertFalse(ScheduleScope.widgetMatches(later, day.addingHours(6).addingTimeInterval(-1), todayOnly: true))
        XCTAssertTrue(ScheduleScope.widgetMatches(later, day.addingHours(6), todayOnly: true))
        let briefing = BriefingData.create(items, [], now: at, goal: 360)
        XCTAssertEqual(briefing.today.rows.map { $0.task.id }, ["early"])
        XCTAssertEqual(briefing.ahead[0].rows.map { $0.task.id }, ["later"])
        XCTAssertTrue(ScheduleCalendarData.entries(items).allSatisfy { $0.day == day })
        let deadlines = [5, 6, -1].map { n in makeTask("deadline-\(n)", TaskKinds.assignment, deadline: day.addingDays(n).addingHours(18)) }
        XCTAssertEqual(BriefingData.create(deadlines, [], now: at, goal: 360).deadlines.map(\.id), ["deadline-5"])
        XCTAssertEqual(DeadlineCountdown.format(day.addingHours(24), day), "24시간")
        XCTAssertEqual(DeadlineCountdown.format(day.addingMinutes(5), day), "05:00")
        XCTAssertEqual(DeadlineCountdown.format(day.addingTimeInterval(1), day), "00:01")
        XCTAssertEqual(RecoveryPlanner.Policy(rest: true, restMinutes: 17).gap, 17)
        XCTAssertEqual(RecoveryPlanner.Policy(rest: false, restMinutes: 17).gap, 0)
    }

    // MARK: V130 subjects, personalization, academic profile, move planner

    func testV130() {
        let d = monday
        var task = makeTask("v130", TaskKinds.assignment, title: "일반물리학 과제", deadline: d.addingDays(3), est: 100, progress: 20, subject: "일반물리학")
        task.dailyGoals = [goal(d, est: 100, baseline: 0, current: 20)]
        XCTAssertEqual(StudyJournal.creditedBySubject([task], d)["일반물리학"], 20)
        var goals = task.dailyGoals
        StudyDuration.record(&goals[0], 0, 35)
        task.dailyGoals = goals
        XCTAssertEqual(StudyJournal.creditedBySubject([task], d)["일반물리학"], 35)
        task.archived = true
        XCTAssertEqual(StudyJournal.creditedBySubject([task], d)["일반물리학"], 35)

        var p = Preferences()
        let items: [TaskItem] = [80, 90, 85].enumerated().map { i, n in
            var t = makeTask("p\(i)", TaskKinds.study, title: "물리학 복습", deadline: d, est: 60, subject: "물리학", completed: true)
            var g = goal(d.addingDays(-i), est: 60, current: 100)
            g.actualSegments = [StudyDurationSegment(0, 100, n)]
            t.dailyGoals = [g]
            return t
        }
        XCTAssertEqual(Personalization.learn(items, p, d).map(\.minutes), [85])

        p.academicEvents = [AcademicEvent(title: "여행", start: d, end: d.addingDays(3))]
        XCTAssertEqual(StudyAvailability.availableMinutes(p.effectiveBlocks, d.addingDays(1), d), 0)
        var events = p.academicEvents
        events[0].blockStudy = false
        p.academicEvents = events
        XCTAssertEqual(p.effectiveBlocks.count, 0)
        let term = AcademicPeriod(title: "1학기", start: d, end: d.addingDays(30))
        p.academicPeriods = [term]
        XCTAssertEqual(AcademicProfile.period(p, d.addingDays(1))?.id, term.id)
        XCTAssertEqual(TaskPriority.display(TaskPriority.legacyCritical), TaskPriority.critical)
        XCTAssertEqual(TaskPriority.rank(TaskPriority.legacyCritical), 3)

        let plan = makeTask("plan", TaskKinds.study, title: "공부", planned: d, start: d.addingHours(10), deadline: d.addingHours(11), est: 60)
        let other = makeTask("other", TaskKinds.study, title: "다른 공부", planned: d, start: d.addingHours(12), deadline: d.addingHours(13), est: 60)
        guard let source = RecoveryPlanner.sources([plan]).first else { return XCTFail("no source") }
        let reserved = ScheduleConflicts.slots([other])
        let unavailable = AvailabilityOccurrences.between([], d, d.addingDays(1))
        XCTAssertFalse(MovePlanner.available(source, d.addingHours(11.5), 60, now: d.addingHours(9), reservations: reserved, unavailable: unavailable, rest: false, liveEnd: nil, liveTaskId: nil).available)
        XCTAssertTrue(MovePlanner.available(source, d.addingHours(13), 60, now: d.addingHours(9), reservations: reserved, unavailable: unavailable, rest: false, liveEnd: nil, liveTaskId: nil).available)
        XCTAssertFalse(MovePlanner.available(source, d.addingHours(13), 60, now: d.addingHours(9), reservations: reserved, unavailable: unavailable, rest: true, liveEnd: nil, liveTaskId: nil).available)
    }

    // MARK: Shared fixtures of Main()

    func fixture() -> (study: TaskItem, exam: TaskItem, step: TaskStep, assignment: TaskItem, blocks: [UnavailableBlock]) {
        let study = makeTask("study", TaskKinds.study, title: "복습", planned: monday, start: monday.addingHours(7), deadline: monday.addingHours(8), est: 60)
        let exam = makeTask("exam", TaskKinds.exam, title: "시험", start: now, deadline: now.addingHours(1))
        let step = makeStep("step", "연습", planned: monday, start: 6, end: 7, est: 90, progress: 50)
        let assignment = makeTask("assignment", TaskKinds.assignment, title: "과제", deadline: monday.addingDays(1).addingHours(12), steps: [step])
        let blocks = [UnavailableBlock(title: "휴식", date: monday, startMinute: 600, endMinute: 630)]
        return (study, exam, step, assignment, blocks)
    }

    func testV124ArchiveAndCalendar() {
        let f = fixture()
        var archivedStudy = f.study
        archivedStudy.id = "calendar-archive"
        archivedStudy.isCompleted = true
        archivedStudy.archived = true
        var archivedExam = f.exam
        archivedExam.id = "calendar-exam"
        archivedExam.isCompleted = true
        archivedExam.archived = true
        var archivedAssignment = f.assignment
        archivedAssignment.id = "calendar-assignment"
        archivedAssignment.isCompleted = true
        archivedAssignment.archived = true
        var removed = f.study
        removed.id = "calendar-deleted"
        removed.archived = true
        removed.isCompleted = true
        removed.removedFromSchedule = true
        var history = [f.study, archivedStudy, archivedExam, archivedAssignment, removed]
        XCTAssertEqual(ScheduleArchive.listTasks(history, archived: false).map(\.id), ["study"])
        XCTAssertEqual(ScheduleArchive.listTasks(history, archived: true).count, 3)
        let historical = ScheduleConflicts.slots(history, includeCompleted: true, calendarHistory: true)
        XCTAssertEqual(historical.count, 4)
        XCTAssertEqual(historical.filter(\.completed).count, 3)
        XCTAssertTrue(historical.allSatisfy { $0.taskId != "calendar-deleted" })
        XCTAssertEqual(ScheduleConflicts.slots(history, includeCompleted: false, calendarHistory: true).map(\.taskId), ["study"])
        XCTAssertEqual(ScheduleConflicts.slots(history, includeCompleted: true).map(\.taskId), ["study"])
        let month = ScheduleCalendarData.entries(history)
        XCTAssertTrue(month.contains { $0.task.id == "calendar-exam" && $0.done && !$0.isPlan })
        XCTAssertTrue(month.contains { $0.task.id == "calendar-assignment" && $0.done && !$0.isPlan })
        XCTAssertTrue(month.contains { $0.task.id == "calendar-assignment" && $0.done && $0.isPlan && $0.color == "AssignmentInk" })
        XCTAssertTrue(month.allSatisfy { $0.task.id != "calendar-deleted" })
        XCTAssertTrue(month.filter { !$0.done }.allSatisfy { $0.task.id == "study" })
        history[1].archived = false
        XCTAssertTrue(ScheduleArchive.listTasks(history, archived: false).contains { $0.id == "calendar-archive" })
        XCTAssertTrue(ScheduleCalendarData.entries(history).contains { $0.task.id == "calendar-archive" && $0.done })

        // V126 project.
        let design = makeStep("project-design", "설계", planned: monday.addingDays(1), start: 10, end: 11, est: 60)
        let project = makeTask("project", TaskKinds.project, title: "팀 프로젝트", deadline: monday.addingDays(3).addingHours(18), steps: [design],
                               goal: monday.addingDays(2).addingHours(18), category: TaskKinds.project)
        XCTAssertEqual(project.effectiveKind, TaskKinds.project)
        XCTAssertTrue(TaskKinds.deadlineOnly(project.effectiveKind))
        XCTAssertTrue(project.scheduleText.hasPrefix("마감 "))
        XCTAssertEqual(project.target(now), project.goalDeadline)
        XCTAssertEqual(WorkloadPlan.cutoff(project), project.deadline)
        XCTAssertEqual(AcademicAssistant.cutoff(project), project.goalDeadline)
        XCTAssertEqual(WorkloadPlan.calendarMinutesOn([project], monday.addingDays(1)), 60)
        XCTAssertEqual(ScheduleConflicts.slots([project]).map(\.kind), [TaskKinds.project])
        let projectEntries = ScheduleCalendarData.entries([project])
        XCTAssertTrue(projectEntries.contains { $0.day == project.deadline.startOfDay && $0.label == "마감" && $0.color == "ProjectInk" })
        XCTAssertTrue(projectEntries.contains { $0.isPlan && $0.color == "ProjectInk" })
        XCTAssertEqual(FocusRisk.assess([project], [], now, dailyGoal: 360).map { $0.task.id }, ["project"])
        let reverse = AcademicAssistant.reverse(project, [project], [], [AcademicAssistant.Part("검토", 30)], now: now, dailyGoal: 120, actual: zero, dayBefore: true)
        XCTAssertEqual(reverse.slots.count, 1)

        var movedTask = makeTask("moved-brief", TaskKinds.study, title: "내일로 미룬 복습", planned: monday.addingDays(1),
                                 start: monday.addingDays(1).addingHours(14), deadline: monday.addingDays(1).addingHours(15), est: 60)
        movedTask.postponements = [PostponementEvent(stepId: nil, title: movedTask.title, recordedAt: now, from: monday, to: monday.addingDays(1), percent: 20)]
        let briefing = BriefingData.create([archivedExam, archivedAssignment, removed, project, movedTask], [], now: now, goal: 360)
        XCTAssertEqual(briefing.ahead.count, 3)
        XCTAssertEqual(briefing.ahead[0].date, monday.addingDays(1))
        XCTAssertEqual(briefing.ahead[2].date, monday.addingDays(3))
        XCTAssertTrue(briefing.today.rows.contains { $0.task.id == "calendar-exam" && $0.done })
        XCTAssertTrue(briefing.today.rows.contains { $0.task.id == "calendar-assignment" && $0.done })
        XCTAssertFalse(briefing.today.rows.contains { $0.task.id == "calendar-deleted" })
        XCTAssertEqual(briefing.today.rows.filter { $0.task.id == "moved-brief" && $0.moved && !$0.done }.count, 1)
        XCTAssertTrue(briefing.ahead[0].rows.contains { $0.task.id == "moved-brief" && !$0.moved })
        XCTAssertEqual(briefing.ahead[0].load, 120)
        XCTAssertEqual(briefing.deadlines.map(\.id), ["project"])
    }

    // MARK: P02–P05 recovery planner

    func testRecoveryPlanner() {
        let f = fixture()
        var tasks = [f.study, f.exam, f.assignment]
        let live = now.addingMinutes(105)
        let plan = RecoveryPlanner.propose(tasks, f.blocks, now: now, weekStart: monday, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: live)
        XCTAssertEqual(plan.offers.count, 2)
        XCTAssertTrue(plan.offers.allSatisfy { $0.start >= live })
        let ordered = plan.offers.sorted { $0.start < $1.start }
        XCTAssertLessThanOrEqual(ordered[0].end, ordered[1].start)
        let stepOffer = plan.offers.first { $0.source.step?.id == "step" }
        XCTAssertEqual(stepOffer.map { $0.end.timeIntervalSince($0.start) }, 45 * 60)
        XCTAssertNil(RecoveryPlanner.validate(plan.offers, tasks, f.blocks, now: now, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: live))
        XCTAssertNil(RecoveryPlanner.validate([plan.offers[1]], tasks, f.blocks, now: now, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: live))
        tasks[2].updateStep("step") { $0.progressPercent = 75 }
        XCTAssertNotNil(RecoveryPlanner.validate(plan.offers, tasks, f.blocks, now: now, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: live))
        tasks[2].updateStep("step") { $0.progressPercent = 50 }
        XCTAssertNotNil(RecoveryPlanner.validate(plan.offers, tasks, f.blocks, now: now, dailyGoal: 360, actual: zero, liveTaskId: "study", liveEnd: live))
        XCTAssertNotNil(RecoveryPlanner.validate(plan.offers, tasks, f.blocks, now: now, dailyGoal: 10, actual: zero, liveTaskId: nil, liveEnd: nil))
        let blocked = [UnavailableBlock(title: "all day", date: monday, startMinute: 0, endMinute: 1440),
                       UnavailableBlock(title: "all day", date: monday.addingDays(1), startMinute: 0, endMinute: 1440)]
        let none = RecoveryPlanner.propose([f.assignment], blocked, now: now, weekStart: monday, dailyGoal: 360, actual: zero)
        XCTAssertEqual(none.offers.count, 0)
        XCTAssertEqual(none.unplaced.count, 1)
        let preview = RecoveryPlanner.preview([f.study, f.exam, f.assignment], plan.offers)
        XCTAssertNotEqual(preview.first { $0.id == "study" }?.startTime, f.study.startTime)
        XCTAssertEqual(preview.first { $0.id == "exam" }?.deadline, f.exam.deadline)
    }

    func testV09ExtensionsNightAndCredit() {
        let deferred = makeTask("deferred", TaskKinds.study, title: "밀린 공부", planned: monday, start: monday.addingHours(7), deadline: monday.addingHours(8), est: 60)
        let weekBlocked = (0..<7).map { UnavailableBlock(title: "불가", date: monday.addingDays($0), startMinute: 0, endMinute: 1440) }
        let weekPlan = RecoveryPlanner.propose([deferred], weekBlocked, now: now, weekStart: monday, dailyGoal: 360, actual: zero)
        XCTAssertEqual(weekPlan.offers.map(\.start), [monday.addingDays(7).addingHours(6)])
        let twoBlocked = (0..<14).map { UnavailableBlock(title: "불가", date: monday.addingDays($0), startMinute: 0, endMinute: 1440) }
        let noSpace = RecoveryPlanner.propose([deferred], twoBlocked, now: now, weekStart: monday, dailyGoal: 360, actual: zero)
        XCTAssertEqual(noSpace.offers.count, 0)
        XCTAssertEqual(noSpace.unplaced.map(\.canExtend), [true])
        let later = RecoveryPlanner.propose([deferred], twoBlocked, now: now, weekStart: monday, dailyGoal: 360, actual: zero, policy: RecoveryPlanner.Policy(extraWeeks: 2))
        XCTAssertEqual(later.offers.map(\.start), [monday.addingDays(14).addingHours(6)])
        let eveningBlocks = [UnavailableBlock(title: "불가", date: monday, startMinute: 0, endMinute: 1320)]
        let evening = RecoveryPlanner.propose([deferred], eveningBlocks, now: monday.addingHours(21), weekStart: monday, dailyGoal: 360, actual: zero, policy: RecoveryPlanner.Policy(extraWeeks: 0))
        XCTAssertEqual(evening.offers.map(\.start), [monday.addingHours(22)])
        XCTAssertEqual(evening.offers.map(\.end), [monday.addingHours(23)])
        let reservedExam = makeTask("fixed", TaskKinds.exam, start: monday.addingHours(9), deadline: monday.addingHours(10))
        let gapPlan = RecoveryPlanner.propose([deferred, reservedExam], [], now: now, weekStart: monday, dailyGoal: 360, actual: zero, policy: RecoveryPlanner.Policy(rest: true))
        XCTAssertEqual(gapPlan.offers.map(\.start), [monday.addingHours(10).addingMinutes(10)])
        XCTAssertNil(RecoveryPlanner.validate(gapPlan.offers, [deferred, reservedExam], [], now: now, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: nil, policy: RecoveryPlanner.Policy(rest: true)))

        let sleep = UnavailableBlock(title: "취침", days: Array(0...6), startMinute: 1380, endMinute: 420)
        let workAtNight = UnavailableBlock(title: "알바", date: monday, startMinute: 1380, endMinute: 30)
        let bed = monday.addingDays(1).addingHours(2)
        let change = StudyAvailability.delaySleep([sleep, workAtNight], monday.addingHours(22.5), bed)
        XCTAssertEqual(change.details.count, 1)
        XCTAssertTrue(sleep.bedtimeOverrides.isEmpty)
        XCTAssertTrue(StudyAvailability.slices(change.blocks, monday.addingDays(1)).contains { $0.title == "취침" && $0.start == 120 && $0.end == 420 })
        XCTAssertTrue(StudyAvailability.slices(change.blocks, monday.addingDays(2)).contains { $0.title == "취침" && $0.start == 0 && $0.end == 420 })
        let nightPlan = RecoveryPlanner.propose([deferred], change.blocks, now: monday.addingHours(23), weekStart: monday, dailyGoal: 30, actual: zero, policy: RecoveryPlanner.Policy(nightUntil: bed))
        XCTAssertEqual(nightPlan.offers.map(\.start), [monday.addingDays(1).addingMinutes(30)])
        XCTAssertTrue(nightPlan.offers.allSatisfy { $0.end <= bed })
        let shortened = StudyAvailability.delaySleep(change.blocks, monday.addingHours(23), monday.addingDays(1).addingHours(1))
        XCTAssertTrue(StudyAvailability.slices(shortened.blocks, monday.addingDays(1)).contains { $0.title == "취침" && $0.start == 60 })

        // Credit progress on the day it was entered, not its future planned date.
        var credit = [makeTask("credit", TaskKinds.study, title: "5시간 공부", planned: monday.addingDays(4), start: monday.addingDays(4).addingHours(9), deadline: monday.addingDays(4).addingHours(14), est: 300)]
        StudyJournal.observe(&credit, now, captureCredit: true)
        credit[0].progressPercent = 20
        StudyJournal.observe(&credit, now)
        XCTAssertEqual(StudyJournal.credited(credit, monday), 60)
        XCTAssertEqual(credit[0].dailyGoals.map(\.creditOnly), [true])
        StudyJournal.observe(&credit, now.addingDays(1), captureCredit: true)
        credit[0].progressPercent = 50
        StudyJournal.observe(&credit, now.addingDays(1))
        XCTAssertEqual(StudyJournal.credited(credit, monday.addingDays(1)), 90)
        StudyJournal.observe(&credit, now.addingDays(2), captureCredit: true)
        credit[0].setCompletionState(true, now: now.addingDays(2))
        StudyJournal.observe(&credit, now.addingDays(2))
        XCTAssertEqual(StudyJournal.credited(credit, monday.addingDays(2)), 150)
        XCTAssertEqual(credit[0].dailyGoals.reduce(0) { $0 + $1.creditMinutes }, 300)
        credit[0].setCompletionState(false, now: now.addingDays(2))
        StudyJournal.observe(&credit, now.addingDays(2))
        XCTAssertEqual(StudyJournal.credited(credit, monday.addingDays(2)), 0)
        credit[0].setCompletionState(true, now: now.addingDays(2))
        StudyJournal.observe(&credit, now.addingDays(2))
        XCTAssertEqual(credit[0].dailyGoals.reduce(0) { $0 + $1.creditMinutes }, 300)
        XCTAssertEqual(StudyJournal.creditDelta(101, 0, 20), 20)
        XCTAssertEqual(StudyJournal.creditDelta(101, 20, 50), 31)
        XCTAssertEqual(StudyJournal.creditDelta(101, 50, 100), 50)
        let result = FocusMetrics.calculateResult(credit, monday.addingDays(2), StudyJournal.credited(credit, monday.addingDays(2)), 360, creditBased: true)
        XCTAssertEqual(result.actual, 150)
        XCTAssertEqual(result.scoreVersion, 3)
        XCTAssertEqual(result.total, 0)
        var history: [String] = []
        let messages = (0..<21).map { _ in CoachMessages.choose(1, history: &history) }
        XCTAssertEqual(Set(messages).count, 21)
        XCTAssertEqual(history.count, 20)
    }

    // MARK: V10 actual durations and undo

    func testV10ActualDurationsAndUndo() {
        var tasks = [makeTask("manual", TaskKinds.study, title: "actual", planned: monday, start: now, deadline: now.addingHours(5), est: 300)]
        StudyJournal.observe(&tasks, now, captureCredit: true)
        tasks[0].progressPercent = 20
        StudyJournal.observe(&tasks, now)
        var goals = tasks[0].dailyGoals
        StudyDuration.record(&goals[0], 0, 90)
        tasks[0].dailyGoals = goals
        tasks[0].progressPercent = 50
        StudyJournal.observe(&tasks, now)
        goals = tasks[0].dailyGoals
        StudyDuration.record(&goals[0], 20, 80)
        tasks[0].dailyGoals = goals
        tasks[0].setCompletionState(true, now: now)
        StudyJournal.observe(&tasks, now)
        goals = tasks[0].dailyGoals
        StudyDuration.record(&goals[0], 50, 100)
        tasks[0].dailyGoals = goals
        XCTAssertEqual(StudyJournal.credited(tasks, monday), 270)
        XCTAssertEqual(tasks[0].estimatedMinutes, 300)
        let before = tasks
        tasks[0].setCompletionState(false, now: now)
        StudyJournal.observe(&tasks, now)
        XCTAssertEqual(StudyJournal.credited(tasks, monday), 170)
        let undo = TaskUndo()
        undo.push(before: before, after: tasks, day: monday, label: "complete")
        XCTAssertEqual(undo.label(monday), "complete")
        tasks[0].focusSessions = 3
        let first = undo.tryUndo(&tasks, day: monday, focusId: nil) { _ in true }
        XCTAssertTrue(first.ok)
        XCTAssertEqual(first.message, "complete 실행 취소 완료")
        XCTAssertTrue(tasks[0].isCompleted)
        XCTAssertEqual(tasks[0].focusSessions, 3)
        XCTAssertEqual(StudyJournal.credited(tasks, monday), 270)
        let archivedBefore = tasks
        tasks[0].archived = true
        undo.push(before: archivedBefore, after: tasks, day: monday, label: "delete")
        XCTAssertEqual(StudyJournal.credited(tasks, monday), 270)
        XCTAssertFalse(undo.tryUndo(&tasks, day: monday, focusId: nil) { _ in false }.ok)
        XCTAssertTrue(tasks[0].archived)
        XCTAssertTrue(undo.tryUndo(&tasks, day: monday, focusId: nil) { _ in true }.ok)
        XCTAssertFalse(tasks[0].archived)
        goals = tasks[0].dailyGoals
        XCTAssertTrue(StudyDuration.correct(&goals[0], 222))
        tasks[0].dailyGoals = goals
        XCTAssertEqual(StudyJournal.credited(tasks, monday), 222)
        let roundTrip = try? DataStore.readTasks(DataStore.encodeTasks(tasks))
        XCTAssertEqual(roundTrip?.first?.dailyGoals.first?.creditMinutes, 222)

        var mixed = goal(monday)
        mixed.creditBaseline = 0
        mixed.creditCurrent = 20
        mixed.creditEstimate = 300
        StudyDuration.record(&mixed, 0, 90)
        mixed.creditCurrent = 50
        XCTAssertEqual(mixed.creditMinutes, 180)
        StudyDuration.trim(&mixed, 10)
        mixed.creditCurrent = 10
        XCTAssertEqual(mixed.creditMinutes, 45)

        var official = [makeTask("official", TaskKinds.assignment, planned: monday, deadline: now.addingHours(2), est: 120)]
        StudyJournal.observe(&official, now, captureCredit: true)
        official[0].setCompletionState(true, now: now)
        StudyJournal.observe(&official, now)
        XCTAssertEqual(StudyJournal.credited(official, monday), 0)
    }

    // MARK: S2 conflicts, batch, risk

    func testS2ConflictsBatchRisk() {
        let night = makeTask("s2-night", TaskKinds.study, title: "night", planned: monday, start: monday.addingHours(23), deadline: monday.addingDays(1).addingHours(1), est: 120)
        let sameDayExam = makeTask("s2-exam", TaskKinds.exam, title: "exam", start: monday.addingDays(1).addingMinutes(30), deadline: monday.addingDays(1).addingHours(2))
        let afterExam = makeTask("s2-adjacent", TaskKinds.study, title: "adjacent", planned: monday.addingDays(1), start: monday.addingDays(1).addingHours(2), deadline: monday.addingDays(1).addingHours(3), est: 60)
        let conflicts = ScheduleConflicts.find([night, sameDayExam, afterExam], [])
        XCTAssertEqual(conflicts.count, 1)
        XCTAssertEqual(conflicts.first?.start, monday.addingDays(1).addingMinutes(30))
        XCTAssertEqual(conflicts.first?.end, monday.addingDays(1).addingHours(1))
        let a = makeStep("a", "first", planned: monday, start: 10, end: 11, est: 60)
        let b = makeStep("b", "second", planned: monday, start: 10.5, end: 11.5, est: 60)
        let stageSteps = makeTask("s2-assignment", TaskKinds.assignment, title: "assignment", deadline: monday.addingDays(5), steps: [a, b])
        let blockedTime = UnavailableBlock(title: "class", date: monday, startMinute: 660, endMinute: 720)
        let nested = ScheduleConflicts.find([stageSteps], [blockedTime])
        XCTAssertEqual(nested.count, 2)
        XCTAssertTrue(nested.contains { $0.left.stepId == "a" && $0.right.stepId == "b" })
        XCTAssertEqual(ScheduleConflicts.newConflicts([stageSteps], [stageSteps], [blockedTime], [blockedTime]).count, 0)
        XCTAssertEqual(ScheduleConflicts.newConflicts([stageSteps], [stageSteps], [], [blockedTime]).count, 1)

        let fixedPlan = makeTask("s2-fixed", TaskKinds.study, title: "fixed", planned: monday, start: monday.addingHours(7), deadline: monday.addingHours(8), est: 60, fixed: true)
        let fixedOffers = RecoveryPlanner.propose([fixedPlan], [], now: now, weekStart: monday, dailyGoal: 360, actual: zero)
        XCTAssertEqual(fixedOffers.offers.count, 0)
        XCTAssertTrue(fixedOffers.unplaced.contains { $0.reason.contains("고정") })
        let target = ScheduleBatch.Selection(taskId: fixedPlan.id, stepId: nil)
        XCTAssertNil(ScheduleBatch.tryBuild([fixedPlan], [ScheduleBatch.Edit(target: target, shiftDays: 1, fixed: nil, priority: nil)], now: now, liveTaskId: nil).0)
        let unlocked = ScheduleBatch.tryBuild([fixedPlan], [ScheduleBatch.Edit(target: target, shiftDays: 1, fixed: false, priority: nil)], now: now, liveTaskId: nil).0
        XCTAssertEqual(unlocked?.proposed.first?.startTime, fixedPlan.startTime?.addingDays(1))
        XCTAssertTrue(fixedPlan.scheduleFixed)
        let aTarget = ScheduleBatch.Selection(taskId: stageSteps.id, stepId: "a")
        XCTAssertNil(ScheduleBatch.tryBuild([stageSteps], [ScheduleBatch.Edit(target: aTarget, shiftDays: 7, fixed: nil, priority: nil)], now: now, liveTaskId: nil).0)
        XCTAssertNil(ScheduleBatch.tryBuild([stageSteps], [ScheduleBatch.Edit(target: aTarget, shiftDays: 1, fixed: nil, priority: nil)], now: now, liveTaskId: stageSteps.id).0)
        let laterBatch = ScheduleBatch.tryBuild([stageSteps], [ScheduleBatch.Edit(target: aTarget, shiftDays: 1, fixed: true, priority: "높음")], now: now, liveTaskId: nil).0
        XCTAssertEqual(laterBatch?.proposed.first?.deadline, stageSteps.deadline)
        XCTAssertEqual(laterBatch?.proposed.first?.steps.first?.scheduleFixed, true)
        XCTAssertEqual(laterBatch?.proposed.first?.steps.first?.estimatedMinutes, 60)
        XCTAssertEqual(laterBatch?.proposed.first?.priority, "높음")

        let riskTask = makeTask("s2-risk", TaskKinds.assignment, title: "risk", deadline: monday.addingHours(11), est: 121)
        XCTAssertEqual(FocusRisk.evaluate([riskTask], [], now, dailyGoal: 360).map(\.level), [3])
    }

    // MARK: V04 / V05 / V07 durations, scope and tomorrow preview

    func testV04ScopeAndPreview() {
        let f = fixture()
        var timed = makeTask("timed", TaskKinds.study, title: "긴 공부", planned: monday, start: monday.addingHours(10), deadline: monday.addingHours(16.5), est: 0)
        XCTAssertEqual(StudyTime.slotMinutes(timed), 390)
        XCTAssertEqual(WorkloadPlan.duration(390), "6시간 30분")
        XCTAssertEqual(timed.totalEstimatedMinutes, 390)
        XCTAssertEqual(timed.remainingEstimatedMinutes, 390)
        XCTAssertEqual(WorkloadPlan.calendarMinutesOn([timed], monday), 390)
        StudyTime.repairMissingEstimates(&timed)
        XCTAssertEqual(timed.estimatedMinutes, 390)
        timed.progressPercent = 50
        XCTAssertEqual(timed.remainingEstimatedMinutes, 195)
        XCTAssertEqual(StudyTime.slotMinutes(timed), 390)
        let midnight = makeTask("night", TaskKinds.study, planned: monday, start: monday.addingHours(23), deadline: monday.addingDays(1).addingHours(1.5))
        XCTAssertEqual(StudyTime.slotMinutes(midnight), 150)
        XCTAssertEqual(WorkloadPlan.duration(150), "2시간 30분")
        XCTAssertEqual(WorkloadPlan.calendarMinutesOn([midnight], monday), 60)
        XCTAssertEqual(WorkloadPlan.calendarMinutesOn([midnight], monday.addingDays(1)), 90)
        XCTAssertEqual(WorkloadPlan.minutesOn([midnight], monday), 150)
        let future = makeTask("future", TaskKinds.study, start: monday.addingDays(2).addingHours(10), deadline: monday.addingDays(2).addingHours(12))
        XCTAssertTrue(ScheduleScope.taskMatches(future, nil))
        XCTAssertFalse(ScheduleScope.taskMatches(future, monday))
        XCTAssertTrue(ScheduleScope.taskMatches(future, monday.addingDays(2)))
        let futureStep = makeStep("future-step", "문제 풀이", planned: monday.addingDays(2), start: 10, end: 16.5)
        var parent = makeTask("parent", TaskKinds.exam, start: monday.addingDays(4).addingHours(9), deadline: monday.addingDays(4).addingHours(11), steps: [futureStep])
        XCTAssertTrue(ScheduleScope.widgetMatches(timed, now, todayOnly: true))
        XCTAssertFalse(ScheduleScope.widgetMatches(future, now, todayOnly: true))
        XCTAssertTrue(ScheduleScope.widgetMatches(parent, now, todayOnly: true))
        XCTAssertTrue(ScheduleScope.widgetMatches(f.assignment, now, todayOnly: true))
        XCTAssertTrue(ScheduleScope.widgetMatches(future, now, todayOnly: false))

        let tomorrow = monday.addingDays(1)
        func previewStudy(_ id: String, _ hour: Double) -> TaskItem {
            makeTask(id, TaskKinds.study, title: id, planned: tomorrow, start: tomorrow.addingHours(hour), deadline: tomorrow.addingHours(hour + 1))
        }
        let next1 = previewStudy("next1", 8)
        let next2 = previewStudy("next2", 10)
        let next3 = previewStudy("next3", 12)
        let nextStep = makeStep("next-step", "세부 공부", planned: tomorrow, start: 9, end: 10, est: 60)
        let nextExam = makeTask("next-exam", TaskKinds.exam, title: "시험", start: tomorrow.addingHours(7), deadline: tomorrow.addingHours(8), steps: [nextStep])
        let officialOnly = makeTask("official-only", TaskKinds.assignment, deadline: tomorrow.addingHours(6))
        var completed = previewStudy("complete", 6)
        completed.isCompleted = true
        var archived = previewStudy("archive", 7)
        archived.archived = true
        let fixtureTasks = [timed, next1, next2, next3, nextExam, officialOnly, completed, archived, future]
        let preview = ScheduleScope.tomorrowPreview(fixtureTasks, now, todayOnly: true)
        XCTAssertEqual(preview.count, 2)
        XCTAssertEqual(preview.first?.task.id, "next1")
        XCTAssertEqual(preview.last?.step?.id, "next-step")
        let overnight = ScheduleScope.tomorrowPreview(fixtureTasks + [midnight], now, todayOnly: true)
        XCTAssertEqual(overnight.map { $0.task.id }, ["next1"])
        XCTAssertEqual(ScheduleScope.tomorrowPreview(fixtureTasks + [midnight, f.study], now, todayOnly: true).count, 0)
        XCTAssertEqual(ScheduleScope.tomorrowPreview(fixtureTasks.filter { $0.id != "timed" }, now, todayOnly: true).count, 3)
        XCTAssertEqual(ScheduleScope.tomorrowPreview(fixtureTasks, now, todayOnly: false).count, 0)

        guard let row = StudyPlanRow.steps([parent], monday).first else { return XCTFail("no row") }
        XCTAssertEqual(row.task.id, "parent")
        XCTAssertEqual(row.step?.id, "future-step")
        XCTAssertTrue(ScheduleScope.planMatches(row, nil))
        XCTAssertFalse(ScheduleScope.planMatches(row, monday))
        XCTAssertTrue(ScheduleScope.planMatches(row, monday.addingDays(2)))
        XCTAssertEqual(futureStep.effectiveEstimatedMinutes, 390)
        XCTAssertEqual(WorkloadPlan.remaining([parent]).reduce(0) { $0 + $1.minutes }, 390)
        parent.updateStep("future-step") { $0.progressPercent = 30 }
        let updated = StudyPlanRow.steps([parent], monday).first
        XCTAssertEqual(updated?.percent, 30)
        XCTAssertEqual(updated?.minutes, 273)

        XCTAssertEqual(StudyTime.tryClock("10:00"), 36000)
        XCTAssertNil(StudyTime.tryClock("10:00:17"))
        XCTAssertNil(StudyTime.tryClock("24:00"))
        XCTAssertEqual(StudyTime.tryClock("10:00:17", allowSeconds: true).map { $0 % 60 }, 17)
        XCTAssertEqual(StudyTime.clock(3661), "01:01")
        XCTAssertEqual(StudyTime.tryEdit(start: "10:00", end: "16:30", fallback: 0, optional: false)?.minutes, 390)
    }

    // MARK: V08 reclose, day-close checkpoint, report-only cancellation

    func testDayCloseCheckpoint() throws {
        var reclose = [makeTask("reclose", TaskKinds.study, title: "재결산", planned: monday, start: monday.addingHours(7), deadline: monday.addingHours(8), est: 60, progress: 100, completed: true)]
        StudyJournal.observe(&reclose, now)
        XCTAssertEqual(reclose[0].dailyGoals.count, 1)
        XCTAssertEqual(reclose[0].dailyGoals.first?.baseline, 100)
        var goals = reclose[0].dailyGoals
        goals[0].closed = true
        reclose[0].dailyGoals = goals
        var firstReport = FocusMetrics.calculateResult(reclose, monday, 0, 360)
        firstReport.closedAt = now
        XCTAssertEqual(firstReport.score, 100)
        XCTAssertEqual(firstReport.actual, 0)
        XCTAssertEqual(firstReport.done, 1)
        XCTAssertEqual(firstReport.scoreVersion, 2)
        let cancellation = DayCloseCheckpoint.forReportCancellation(reclose, firstReport, nil)
        cancellation.apply(&reclose, after: false)
        reclose[0].setCompletionState(false, now: now)
        StudyJournal.observe(&reclose, now)
        let changed = FocusMetrics.calculateResult(reclose, monday, 0, 360)
        XCTAssertEqual(reclose[0].progressPercent, 0)
        XCTAssertEqual(changed.done, 0)
        XCTAssertEqual(changed.score, 0)
        reclose[0].setCompletionState(true, now: now.addingHours(1))
        StudyJournal.observe(&reclose, now.addingHours(1))
        let fresh = FocusMetrics.calculateResult(reclose, monday, 0, 360)
        XCTAssertEqual(fresh.score, 100)
        XCTAssertEqual(fresh.done, 1)
        XCTAssertEqual(fresh.total, 1)
        var officialCheck = makeTask("official", TaskKinds.exam, deadline: now, progress: 100, completed: true)
        officialCheck.setCompletionState(false, now: now)
        XCTAssertEqual(officialCheck.overallProgress, 100)
        XCTAssertFalse(officialCheck.isCompleted)

        // Closing patch round-trip: one moved ordinary task and a linked step.
        let date = monday
        var timed = makeTask("timed", TaskKinds.study, title: "긴 공부", planned: monday, start: monday.addingHours(10), deadline: monday.addingHours(16.5), est: 390, progress: 20)
        timed.dailyGoals = [DailyStudyGoal(day: date, stepId: nil, title: timed.title, baseline: 0, current: 20, estimatedMinutes: 390)]
        let futureStep = makeStep("future-step", "문제 풀이", planned: monday.addingDays(2), start: 10, end: 16.5, progress: 30)
        let parent = makeTask("parent", TaskKinds.exam, start: monday.addingDays(4).addingHours(9), deadline: monday.addingDays(4).addingHours(11), steps: [futureStep])
        let originalDue = parent.deadline
        var objects = [timed, parent]
        let before = objects.map { DayCloseTaskState.capture($0, date) }
        objects[0].progressPercent = 60
        objects[0].plannedDate = monday.addingDays(1)
        StudyTime.moveStudy(&objects[0], monday.addingDays(1))
        goals = objects[0].dailyGoals
        goals[0].moved = true
        goals[0].closed = true
        objects[0].dailyGoals = goals
        objects[0].postponements = [PostponementEvent(stepId: nil, title: "", recordedAt: now, from: monday, to: monday.addingDays(1), percent: 60)]
        objects[1].updateStep("future-step") { s in
            s.progressPercent = 100
            s.done = true
        }
        var result = FocusDayResult(day: date, actual: 120, goal: 360, done: 0, total: 0, moved: 0, score: 50, completionRatio: nil, scoreVersion: 3)
        result.closedAt = now
        let checkpoint = DayCloseCheckpoint(day: date, previousEnded: nil, result: result, phase: .closed, patches: DayCloseCheckpoint.diff(before, objects.map { DayCloseTaskState.capture($0, date) }))
        let parsed = try JSONParser.parse(JSONWriter.data(.object(checkpoint.json)))
        guard let restoredObject = parsed.objectValue, let restored = DayCloseCheckpoint(json: restoredObject) else { return XCTFail("round trip") }
        XCTAssertTrue(restored.isValid)
        XCTAssertTrue(restored.matches(objects, after: true))
        XCTAssertFalse(restored.matches(objects, after: false))
        objects[1].updateStep("future-step") { $0.progressPercent = 80 }
        XCTAssertFalse(restored.matches(objects, after: true))
        objects[1].updateStep("future-step") { $0.progressPercent = 100 }
        let future = makeTask("future", TaskKinds.study, start: monday.addingDays(2).addingHours(10), deadline: monday.addingDays(2).addingHours(12))
        var withNew = objects + [future]
        XCTAssertTrue(restored.matches(withNew, after: true))
        restored.apply(&withNew, after: false)
        XCTAssertTrue(restored.matches(withNew, after: false))
        XCTAssertEqual(withNew[0].startTime, monday.addingHours(10))
        XCTAssertEqual(withNew[0].progressPercent, 20)
        XCTAssertEqual(withNew[0].dailyGoals.first?.closed, false)
        XCTAssertEqual(withNew[0].postponements.count, 0)
        XCTAssertEqual(withNew[1].step("future-step")?.progressPercent, 30)
        XCTAssertEqual(withNew[1].step("future-step")?.done, false)
        XCTAssertEqual(withNew[1].deadline, originalDue)
        XCTAssertEqual(withNew[2].startTime, monday.addingDays(2).addingHours(10))
        restored.apply(&withNew, after: true)
        XCTAssertTrue(restored.matches(withNew, after: true))

        // Legacy report (no ClosedAt) can be reopened without reversing moves.
        var legacy = FocusDayResult(day: date, actual: 120, goal: 360, done: 0, total: 0, moved: 0, score: 55, completionRatio: nil, scoreVersion: 2)
        legacy.closedAt = nil
        var timedGoals = withNew[0].dailyGoals
        var past = DailyStudyGoal(day: date.addingDays(-1), stepId: nil, title: "과거", baseline: 0, current: 0, estimatedMinutes: 0)
        past.closed = true
        timedGoals.append(past)
        withNew[0].dailyGoals = timedGoals
        let latestDate = withNew[0].plannedDate
        let latestProgress = withNew[0].progressPercent
        let latestMoves = withNew[0].postponements.count
        let reportOnly = DayCloseCheckpoint.forReportCancellation(withNew, legacy, nil)
        let reportParsed = try JSONParser.parse(JSONWriter.data(.object(reportOnly.json)))
        guard let reportObject = reportParsed.objectValue, let reportRoundTrip = DayCloseCheckpoint(json: reportObject) else { return XCTFail("report round trip") }
        XCTAssertTrue(reportRoundTrip.isValid)
        XCTAssertTrue(reportRoundTrip.reportOnly)
        XCTAssertTrue(reportRoundTrip.matches(withNew, after: true))
        XCTAssertEqual(withNew[0].dailyGoals.first { $0.day == date }?.closed, true)
        reportRoundTrip.apply(&withNew, after: false)
        XCTAssertTrue(reportRoundTrip.matches(withNew, after: false))
        XCTAssertEqual(withNew[0].dailyGoals.first { $0.day == date }?.closed, false)
        XCTAssertEqual(withNew[0].dailyGoals.first { $0.day == date.addingDays(-1) }?.closed, true)
        XCTAssertEqual(withNew[0].plannedDate, latestDate)
        XCTAssertEqual(withNew[0].progressPercent, latestProgress)
        XCTAssertEqual(withNew[0].postponements.count, latestMoves)
        XCTAssertEqual(withNew[1].deadline, originalDue)
        reportRoundTrip.apply(&withNew, after: true)
        XCTAssertTrue(reportRoundTrip.matches(withNew, after: true))
    }

    // MARK: Stage 4 analytics, postponement counts, subject recognition, focus groups

    func testAnalyticsPostponementsSubjects() {
        var efficiency = DailyStudyGoal(day: monday, stepId: nil, title: "", baseline: 0, current: 100, estimatedMinutes: 120)
        efficiency.creditEstimate = 120
        efficiency.creditBaseline = 0
        efficiency.creditCurrent = 100
        efficiency.actualSegments = [StudyDurationSegment(0, 50, 45)]
        let other = DailyStudyGoal(day: monday, stepId: nil, title: "", baseline: 0, current: 100, estimatedMinutes: 90)
        let comparison = StudyAnalytics.compare([efficiency, other])
        XCTAssertEqual(comparison.estimated, 210)
        XCTAssertEqual(comparison.comparableExpected, 60)
        XCTAssertEqual(comparison.comparableActual, 45)
        XCTAssertEqual(comparison.difference, -15)

        var moveTask = makeTask("move-test", TaskKinds.study, title: "move", planned: monday, deadline: monday.addingDays(3))
        let moveDay = monday.addingHours(12)
        XCTAssertTrue(PostponementLog.record(&moveTask, nil, monday, monday.addingDays(1), 0, moveDay))
        XCTAssertTrue(PostponementLog.record(&moveTask, nil, monday, monday.addingDays(1), 0, moveDay, reason: "일정 복구: 충돌", manual: false))
        XCTAssertTrue(PostponementLog.record(&moveTask, nil, monday, monday.addingDays(2), 0, moveDay))
        var events = moveTask.postponements
        events.append(PostponementEvent(stepId: nil, title: "", recordedAt: moveDay, from: monday, to: monday, percent: 0, reason: "일정 추천 적용"))
        events.append(PostponementEvent(stepId: nil, title: "", recordedAt: moveDay, from: monday, to: monday, percent: 0, imported: true))
        events.append(PostponementEvent(stepId: nil, title: "", recordedAt: monday.addingDays(-1).addingHours(12), from: monday, to: monday, percent: 0, manual: true))
        moveTask.postponements = events
        XCTAssertEqual(PostponementLog.weeklyManualCount([moveTask], monday.addingDays(6)), 2)
        XCTAssertEqual(PostponementLog.weeklyManualCount([moveTask], monday.addingDays(7)), 0)
        XCTAssertEqual(PostponementLog.weekStart(monday.addingDays(6)), monday)
        XCTAssertEqual(PostponementLog.total(moveTask), 3)
        XCTAssertEqual(PostponementLog.rawCount(moveTask), 6)
        PostponementLog.rollback(&moveTask, 3)
        XCTAssertEqual(PostponementLog.rawCount(moveTask), 3)
        XCTAssertEqual(PostponementLog.total(moveTask), 2)
        XCTAssertEqual(PostponementLog.badge(2), "2번 미룸!")

        let aliases = ["일물": "일반물리학", "공수": "공학수학"]
        let known = ["일반물리학", "공학수학", "MATLAB"]
        for title in ["일반물리학 공부", "일반물리학 과제", "일반물리학 복습하기", "일반물리학 예습", "일반물리학 시험공부", "일반물리학 리포트 제출", "일반물리학 중간고사", "일물 복습", "일반물리학복습"] {
            XCTAssertEqual(SubjectRecognition.recognize(title, subjects: known, aliases: aliases).subject, "일반물리학", title)
        }
        XCTAssertEqual(SubjectRecognition.recognize("공수 3장 공부", subjects: known, aliases: aliases).subject, "공학수학")
        XCTAssertNil(SubjectRecognition.recognize("우체국 가기", subjects: known, aliases: aliases).subject)
        XCTAssertNil(SubjectRecognition.candidate("우체국 가기"))
        XCTAssertEqual(SubjectRecognition.recognize("경제학 중간고사", subjects: known, aliases: aliases).proposed, "경제학")
        XCTAssertTrue(SubjectRecognition.recognize("일반물리학 및 공학수학 공부", subjects: known, aliases: aliases).ambiguous)
        for title in ["일반물리학 역학 오답노트 정리", "일반물리학 열역학 실험 보고서", "일반 물리학 기출문제", "일물 2단원 예제 풀이"] {
            XCTAssertEqual(SubjectRecognition.recognize(title, subjects: known, aliases: aliases).subject, "일반물리학", title)
        }
        XCTAssertEqual(SubjectRecognition.recognize("MATLAB 배열 인덱싱 연습", subjects: known, aliases: aliases).subject, "MATLAB")
        XCTAssertEqual(SubjectRecognition.recognize("일반물리학 실험 보고서", subjects: [], aliases: [:]).proposed, "일반물리학")
        XCTAssertEqual(SubjectRecognition.recognize("경제학복습", subjects: known, aliases: aliases).proposed, "경제학")
        XCTAssertNil(SubjectRecognition.recognize("일반물리학 및 공학수학 공부", subjects: known, aliases: aliases).subject)

        var unestimated = makeTask("unestimated", TaskKinds.assignment, title: "미설정", deadline: monday.addingDays(1),
                                   steps: [makeStep("x", "입력 안 함", planned: nil), makeStep("y", "예상 있음", planned: nil, est: 30)])
        XCTAssertTrue(FocusRisk.hasMissingEstimate(unestimated))
        unestimated.updateStep("x") { $0.done = true }
        XCTAssertFalse(FocusRisk.hasMissingEstimate(unestimated))

        let records = [
            FocusRecord(taskId: nil, stepId: nil, start: monday.addingHours(5), end: monday.addingHours(7), title: "", subject: "물리", manual: false),
            FocusRecord(taskId: nil, stepId: nil, start: monday.addingHours(6.5), end: monday.addingHours(8), title: "", subject: "물리", manual: false),
            FocusRecord(taskId: nil, stepId: nil, start: monday.addingHours(8), end: monday.addingHours(8.5), title: "", subject: "", manual: false)
        ]
        let bounds = FocusRecordGroups.bounds(records, now, .week)
        let groups = FocusRecordGroups.summaries(records, bounds.start, bounds.end)
        XCTAssertEqual(bounds.start, monday.addingHours(6))
        XCTAssertEqual(groups.first { $0.subject == "물리" }?.minutes, 120)
        XCTAssertEqual(groups.first { $0.subject == "미분류" }?.minutes, 30)
        let slices = FocusRecordGroups.slices(Array(records.prefix(1)), monday.addingDays(-1), now)
        XCTAssertEqual(slices.count, 2)
        XCTAssertEqual(slices.first?.day, monday.addingDays(-1))
        XCTAssertEqual(slices.last?.day, monday)
        XCTAssertEqual(slices.first?.end, slices.last?.start)
    }

    // MARK: Academic assistant (reverse plan, recommend, learn, patterns, risk numbers)

    func testAcademicAssistant() {
        var exam = makeTask("academicExam", TaskKinds.exam, title: "물리학 시험", start: monday.addingDays(3).addingHours(10), deadline: monday.addingDays(3).addingHours(11), est: 150, subject: "일반물리학")
        let block = UnavailableBlock(title: "수업", date: monday.addingDays(2), startMinute: 360, endMinute: 1380)
        let parts = [AcademicAssistant.Part("1장", 50), AcademicAssistant.Part("2장", 50), AcademicAssistant.Part("복습", 50)]
        let reverse = AcademicAssistant.reverse(exam, [exam], [block], parts, now: now, dailyGoal: 150, actual: zero, dayBefore: true)
        XCTAssertEqual(reverse.missing.count, 0)
        XCTAssertEqual(reverse.slots.map { $0.part.title }, ["1장", "2장", "복습"])
        let examDay = monday.addingDays(3)
        XCTAssertTrue(reverse.slots.allSatisfy { $0.end <= examDay && $0.start >= now && $0.start.startOfDay != monday.addingDays(2) })
        for (x, y) in zip(reverse.slots, reverse.slots.dropFirst()) {
            XCTAssertLessThanOrEqual(x.end, y.start)
        }
        XCTAssertGreaterThan(AcademicAssistant.reverse(exam, [exam], [block], parts, now: now, dailyGoal: 45, actual: zero, dayBefore: true).missing.count, 0)
        let rec = AcademicAssistant.recommend([exam], [], now)
        XCTAssertEqual(rec?.task.id, "academicExam")
        XCTAssertGreaterThan(rec?.available ?? 0, 0)
        XCTAssertNil(AcademicAssistant.recommend([exam], [UnavailableBlock(title: "수업", date: monday, startMinute: 540, endMinute: 600)], now))
        exam.dailyGoals = (1...3).map { i in
            var g = DailyStudyGoal(day: monday.addingDays(-i), stepId: nil, title: "", baseline: 0, current: 100, estimatedMinutes: 60)
            g.creditEstimate = 60
            g.creditBaseline = 0
            g.creditCurrent = 100
            g.creditSubject = "일반물리학"
            g.closed = true
            g.actualSegments = [StudyDurationSegment(0, 100, 90)]
            return g
        }
        let learned = AcademicAssistant.learn([exam], monday)
        XCTAssertEqual(learned.count, 1)
        XCTAssertEqual(learned.first?.records, 3)
        XCTAssertEqual(learned.first?.suggest(40), 60)
        XCTAssertEqual(AcademicAssistant.learn([exam], monday.addingDays(100)).count, 0)
        XCTAssertEqual(AcademicAssistant.patterns([exam], monday).reduce(0) { $0 + $1.done }, 3)
        XCTAssertEqual(AcademicAssistant.timePatterns([exam], monday).count, 0)
        var goals = exam.dailyGoals
        goals[0].plannedStartAt = monday.addingDays(-1).addingHours(9)
        exam.dailyGoals = goals
        XCTAssertEqual(AcademicAssistant.timePatterns([exam], monday).map(\.label), ["06–12시"])
        let assessed = FocusRisk.assess([exam], [], now, dailyGoal: 360).first
        XCTAssertEqual(assessed?.required, 150)
        XCTAssertGreaterThanOrEqual(assessed?.available ?? 0, 150)

        let changedPlan = makeTask("changedPlan", TaskKinds.study, title: "충돌 공부", planned: monday.addingDays(1), start: monday.addingDays(1).addingHours(18), deadline: monday.addingDays(1).addingHours(19), est: 60)
        let unrelated = makeTask("unrelated", TaskKinds.study, title: "다른 밀린 공부", planned: monday.addingDays(-1), start: monday.addingDays(-1).addingHours(18), deadline: monday.addingDays(-1).addingHours(19), est: 60)
        let surprise = UnavailableBlock(title: "약속", date: monday.addingDays(1), startMinute: 1080, endMinute: 1140)
        let only: Set<String> = [ScheduleConflicts.key(changedPlan.id, nil)]
        let scenario = RecoveryPlanner.propose([changedPlan, unrelated], [surprise], now: now, weekStart: monday, dailyGoal: 360, actual: zero, policy: RecoveryPlanner.Policy(), onlyKeys: only)
        XCTAssertEqual(scenario.offers.map { $0.source.task.id }, ["changedPlan"])
        XCTAssertNil(RecoveryPlanner.validate(scenario.offers, [changedPlan, unrelated], [surprise], now: now, dailyGoal: 360, actual: zero, liveTaskId: nil, liveEnd: nil))
        XCTAssertEqual(AcademicAssistant.lastFit(now, now.addingHours(2), 30, [(now.addingMinutes(70), now.addingMinutes(120))]), now.addingMinutes(40))
    }

    // MARK: Study review and widget groups (Mac additions built on the ports)

    func testWidgetGroupsAndReview() {
        let f = fixture()
        let groups = WidgetGroups.build([f.study, f.exam, f.assignment], now, todayOnly: true)
        XCTAssertEqual(groups.map(\.label), ["할 일", "시험", "과제"])
        XCTAssertTrue(WidgetGroups.countText(groups).hasSuffix("개 남음"))
        var prefs = Preferences()
        prefs.dailyGoalMinutes = 360
        let review = StudyReview.build(history: [f.study, f.exam, f.assignment], prefs: prefs, now: now)
        XCTAssertEqual(review.summary, "오늘 목표 없음")
        XCTAssertEqual(review.movedEmpty, "오늘 미룬 공부가 없어요. 계획을 잘 지켰네요!")
        XCTAssertEqual(review.urgent.map { $0.task.id }, ["exam", "assignment"])
    }
}

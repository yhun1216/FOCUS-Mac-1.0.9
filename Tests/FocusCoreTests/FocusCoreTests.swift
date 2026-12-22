import XCTest
@testable import FocusCore

final class FocusCoreTests: XCTestCase {
    private func local(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi
        return DotNetDate.calendar.date(from: c)!
    }

    /// Legacy FOCUS JSON shape, including fields the Mac build does not model.
    private let windowsJSON = """
    [
      {
        "Id": "abc123",
        "Title": "선형대수 \\uC911\\uAC04\\uACE0\\uC0AC 😀",
        "CreatedAt": "2026-12-01T10:00:00+09:00",
        "Category": "",
        "Priority": "높음",
        "Kind": "시험",
        "StartTime": "2026-12-24T10:00:00+09:00",
        "Deadline": "2026-12-24T11:15:00.1234567+09:00",
        "HasDeadline": false,
        "IsCompleted": false,
        "Subject": "선형대수",
        "EstimatedMinutes": 600,
        "ProgressPercent": 0,
        "DailyGoals": [{"Day": "2026-12-20T00:00:00", "Baseline": 0, "Current": 30, "Moved": false}],
        "Postponements": [],
        "FutureField": {"keep": [1, 2.5, true, null]},
        "Steps": [
          {"Id": "s1", "Title": "1장", "Done": true, "ProgressPercent": 100, "PlannedDate": "2026-12-20T00:00:00", "PlannedStartTime": "19:00:00", "PlannedEndTime": "21:00:00", "EstimatedMinutes": 120},
          {"Id": "s2", "Title": "2장", "Done": false, "ProgressPercent": 50, "PlannedDate": null, "PlannedStartTime": null, "PlannedEndTime": null, "EstimatedMinutes": 0}
        ]
      },
      {
        "Id": "def456",
        "Title": "야간 공부",
        "Kind": "해야 할 일",
        "StartTime": "2026-12-21T23:30:00",
        "Deadline": "2026-12-22T01:00:00",
        "EstimatedMinutes": 0,
        "Steps": null
      }
    ]
    """

    func testReadsLegacyTasksAndPreservesUnknownFields() throws {
        let tasks = try DataStore.readTasks(Data(windowsJSON.utf8))
        XCTAssertEqual(tasks.count, 2)
        let exam = tasks[0]
        XCTAssertEqual(exam.title, "선형대수 중간고사 😀")
        XCTAssertEqual(exam.effectiveKind, TaskKinds.exam)
        XCTAssertEqual(exam.steps.count, 2)
        XCTAssertEqual(exam.steps[0].plannedStart, 19 * 3600)
        // weights 120 and 1 (unknown estimate → 1): (120*100 + 1*50) / 121 → 99 cap
        XCTAssertEqual(exam.overallProgress, 99)

        let data = DataStore.encodeTasks(tasks)
        let again = try DataStore.readTasks(data)
        XCTAssertEqual(again[0].raw["FutureField"], tasks[0].raw["FutureField"])
        XCTAssertEqual(again[0].raw["DailyGoals"], tasks[0].raw["DailyGoals"])
        XCTAssertEqual(again[0].deadline.timeIntervalSince1970, exam.deadline.timeIntervalSince1970, accuracy: 0.001)
        // Null steps become an empty list and missing estimates are repaired from the slot.
        XCTAssertEqual(again[1].steps.count, 0)
        XCTAssertEqual(again[1].estimatedMinutes, 90)
    }

    func testRejectsMissingDeadline() {
        let bad = #"[{"Id":"x","Title":"t","Deadline":"0001-01-01T00:00:00"}]"#
        XCTAssertThrowsError(try DataStore.readTasks(Data(bad.utf8)))
    }

    func testDateRoundTrip() {
        let d = local(2026, 12, 21, 9, 5)
        let s = DotNetDate.format(d)
        XCTAssertTrue(s.hasPrefix("2026-12-21T09:05:00"))
        XCTAssertEqual(DotNetDate.parse(s), d)
        XCTAssertNil(DotNetDate.parse("0001-01-01T00:00:00"))
        XCTAssertEqual(DotNetDate.parse("2026-12-21T00:00:00Z"), Date(timeIntervalSince1970: 1_797_811_200))
        XCTAssertEqual(DotNetDate.parseTimeSpan("1.02:03:04.5"), 86400 + 2 * 3600 + 3 * 60 + 4)
        XCTAssertEqual(DotNetDate.formatTimeSpan(19 * 3600), "19:00:00")
    }

    func testStudyDayBoundaryIsSixAM() {
        XCTAssertEqual(StudyTime.studyDay(local(2026, 12, 22, 5, 59)), local(2026, 12, 21))
        XCTAssertEqual(StudyTime.studyDay(local(2026, 12, 22, 6, 0)), local(2026, 12, 22))
    }

    func testOvernightDuration() {
        XCTAssertEqual(StudyTime.duration(23 * 3600 + 1800, 3600), 90)
        XCTAssertNil(StudyTime.duration(3600, 3600))
        XCTAssertEqual(StudyTime.endAt(local(2026, 12, 21), 23 * 3600, 3600), local(2026, 12, 22, 1))
    }

    func testOvernightPlanStaysOnStartStudyDay() throws {
        let tasks = try DataStore.readTasks(Data(windowsJSON.utf8))
        let rows = Schedule.todayRows(tasks, now: local(2026, 12, 22, 0, 30))
        XCTAssertTrue(rows.contains { $0.task.id == "def456" })
    }

    func testConflicts() throws {
        var a = TaskItem.make(kind: TaskKinds.study, title: "A")
        a.startTime = local(2026, 12, 21, 9)
        a.deadline = local(2026, 12, 21, 10)
        let hits = Schedule.conflicts([a], blocks: [], start: local(2026, 12, 21, 9, 30), end: local(2026, 12, 21, 11), ignoringTask: nil)
        XCTAssertEqual(hits.count, 1)
        let none = Schedule.conflicts([a], blocks: [], start: local(2026, 12, 21, 10), end: local(2026, 12, 21, 11), ignoringTask: nil)
        XCTAssertTrue(none.isEmpty)
        let block = UnavailableBlock(title: "수업", days: [1], startMinute: 600, endMinute: 720) // Monday
        let blocked = Schedule.conflicts([], blocks: [block], start: local(2026, 12, 21, 11), end: local(2026, 12, 21, 13), ignoringTask: nil)
        XCTAssertEqual(blocked.count, 1)
    }

    func testCompletionReopenResetsDirectStudy() {
        var t = TaskItem.make(kind: TaskKinds.study, title: "x")
        t.progressPercent = 100
        t.setCompletion(true)
        XCTAssertNotNil(t.completedAt)
        t.setCompletion(false)
        XCTAssertEqual(t.progressPercent, 0)
        XCTAssertNil(t.completedAt)
    }

    func testStoreProtectsCorruptFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("focus-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = DataStore(directory: dir)
        try Data("[{broken".utf8).write(to: store.tasksFile)
        let (tasks, message) = store.loadTasks()
        XCTAssertTrue(tasks.isEmpty)
        XCTAssertNotNil(message)
        XCTAssertNotNil(store.saveTasks([TaskItem.make(kind: TaskKinds.study, title: "덮어쓰기 금지")]))
        XCTAssertEqual(try Data(contentsOf: store.tasksFile), Data("[{broken".utf8))
    }

    func testStoreSavesAndSnapshots() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("focus-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = DataStore(directory: dir)
        _ = store.loadTasks()
        XCTAssertNil(store.saveTasks([TaskItem.make(kind: TaskKinds.study, title: "1")]))
        XCTAssertNil(store.saveTasks([TaskItem.make(kind: TaskKinds.study, title: "2")]))
        // TaskStore.Save snapshots before and after a change (Windows): "1" then "2".
        XCTAssertEqual(store.backups().count, 2)
        XCTAssertEqual(store.dailyBackups().count, 1)
        let (loaded, _) = store.loadTasks()
        XCTAssertEqual(loaded.first?.title, "2")
    }
}

import XCTest
@testable import FocusCore

/// Ports of tests/FocusCore.Tests/Program.cs (pure helpers, recovery journal,
/// full backup, timetable geometry, availability occurrences).
final class WindowsCoreTests: XCTestCase {
    func local(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y
        c.month = mo
        c.day = d
        c.hour = h
        c.minute = mi
        c.second = s
        return DotNetDate.calendar.date(from: c)!
    }

    func testRefreshCadence() {
        let day = local(2026, 12, 19, 6)
        let cadence = RefreshCadence()
        XCTAssertTrue(cadence.due(day))
        XCTAssertFalse(cadence.due(day.addingTimeInterval(59)))
        XCTAssertTrue(cadence.due(day.addingMinutes(1)))
        XCTAssertTrue(cadence.due(day))
        XCTAssertTrue(cadence.due(day.addingDays(1)))
        let slow = RefreshCadence()
        XCTAssertTrue(slow.due(day, minutes: 5))
        XCTAssertFalse(slow.due(day.addingMinutes(4), minutes: 5))
        XCTAssertTrue(slow.due(day.addingMinutes(5), minutes: 5))
    }

    func testScoreAndUnion() {
        let day = local(2026, 12, 19, 6)
        XCTAssertEqual(StudyMath.calculateScore(270, 360, 0.625), 70)
        XCTAssertEqual(StudyMath.calculateScore(400, 360, 1), 100)
        XCTAssertEqual(StudyMath.calculateScore(0, 360, 1), 100)
        XCTAssertEqual(StudyMath.calculateScore(0, 360, 0.5), 50)
        XCTAssertEqual(StudyMath.calculateScore(180, 360, nil), 50)
        XCTAssertEqual(StudyMath.calculateScore(0, 360, nil), 0)
        XCTAssertEqual(StudyMath.unionMinutes([(day.addingMinutes(-10), day.addingMinutes(10))], day, day.addingDays(1)), 10)
        let parts = [(day, day.addingMinutes(20)), (day.addingMinutes(10), day.addingMinutes(30)), (day.addingMinutes(30), day.addingMinutes(40))]
        XCTAssertEqual(StudyMath.unionMinutes(parts, day, day.addingHours(1)), 40)
        XCTAssertEqual(FocusMetrics.grade(100), "S")
        XCTAssertEqual(FocusMetrics.grade(90), "A")
        XCTAssertEqual(FocusMetrics.grade(70), "B")
        XCTAssertEqual(FocusMetrics.grade(50), "C")
        XCTAssertEqual(FocusMetrics.grade(20), "D")
        XCTAssertEqual(FocusMetrics.grade(19), "F")
    }

    private func allVisible(_ layout: WidgetLayout.Layout, _ counts: [Int]) -> Bool {
        var actual: [String] = []
        for band in layout.bands {
            for s in band.sections where s.group >= 0 {
                for i in s.start..<(s.start + s.count) {
                    actual.append("\(s.group):\(i)")
                }
            }
        }
        var expected: [String] = []
        for (g, n) in counts.enumerated() {
            for i in 0..<n {
                expected.append("\(g):\(i)")
            }
        }
        return layout.hidden == 0 && actual.sorted() == expected.sorted() && actual.count == expected.count
    }

    func testWidgetLayout() {
        for n in [0, 1, 2, 3, 4, 5, 6, 10, 15] {
            let layout = WidgetLayout.chooseAdaptive([n], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 520, availableWidth: 1000, availableHeight: 400)
            XCTAssertTrue(allVisible(layout, [n]), "fit \(n)")
            XCTAssertEqual(layout.rows, n == 0 ? 0 : n <= 3 ? 1 : 2, "rows \(n)")
            XCTAssertLessThanOrEqual(layout.contentWidth, layout.windowWidth)
            XCTAssertLessThanOrEqual(layout.windowWidth, 1000)
            XCTAssertLessThanOrEqual(layout.contentHeight(42), 400)
        }
        let grouped = WidgetLayout.chooseAdaptive([3, 4, 2], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 520, availableWidth: 1000, availableHeight: 400)
        XCTAssertTrue(allVisible(grouped, [3, 4, 2]))
        XCTAssertEqual(grouped.rows, 2)
        XCTAssertEqual(grouped.bands.count, 1)
        XCTAssertEqual(grouped.cellWidth, 112)
        let split = WidgetLayout.chooseAdaptive([1, 1, 1, 1], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 300, availableWidth: 340, availableHeight: 400)
        XCTAssertTrue(allVisible(split, [1, 1, 1, 1]))
        XCTAssertEqual(split.bands.count, 2)
        XCTAssertEqual(split.rows, 2)
        XCTAssertLessThanOrEqual(split.windowWidth, 340)
        let narrow = WidgetLayout.chooseAdaptive([8], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 320, availableWidth: 440, availableHeight: 400)
        XCTAssertTrue(allVisible(narrow, [8]))
        XCTAssertEqual(narrow.rows, 2)
        XCTAssertGreaterThanOrEqual(narrow.cellWidth, 94)
        XCTAssertLessThan(narrow.cellWidth, 112)
        let custom = WidgetLayout.chooseAdaptive([6], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 320, availableWidth: 1000, availableHeight: 400, preferredWindowWidth: 350)
        XCTAssertTrue(allVisible(custom, [6]))
        XCTAssertGreaterThan(custom.windowWidth, 350)
        XCTAssertEqual(custom.rows, 2)
        let largeFont = WidgetLayout.chooseAdaptive([4], preferredCell: 204, minimumCell: 190, cellHeight: 52, headerWidth: 520, availableWidth: 1000, availableHeight: 400)
        XCTAssertTrue(allVisible(largeFont, [4]))
        XCTAssertEqual(largeFont.cellWidth, 204)
        let overflow = WidgetLayout.chooseAdaptive([60, 5, 5, 3], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 400, availableWidth: 520, availableHeight: 400, previewGroup: 3)
        XCTAssertGreaterThan(overflow.hidden, 0)
        XCTAssertGreaterThan(overflow.visible, 0)
        XCTAssertLessThanOrEqual(overflow.rows, 2)
        XCTAssertLessThanOrEqual(overflow.windowWidth, 520)
        let sections = overflow.bands.flatMap { $0.sections }
        XCTAssertEqual(sections.filter { $0.group < 0 }.count, 1)
        XCTAssertTrue(sections.allSatisfy { $0.group != 3 })
        let shortScreen = WidgetLayout.chooseAdaptive([3], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 300, availableWidth: 600, availableHeight: 55)
        XCTAssertTrue(allVisible(shortScreen, [3]))
        XCTAssertEqual(shortScreen.rows, 1)
        XCTAssertLessThanOrEqual(shortScreen.contentHeight(42), 55)
        let tiny = WidgetLayout.chooseAdaptive([5], preferredCell: 112, minimumCell: 94, cellHeight: 42, headerWidth: 100, availableWidth: 80, availableHeight: 30)
        XCTAssertEqual(tiny.hidden, 5)
        XCTAssertEqual(tiny.contentHeight(42), 0)
        XCTAssertLessThanOrEqual(tiny.windowWidth, 80)
    }

    func testRecoverySlotsAndGaps() {
        let morning = local(2026, 12, 19, 9)
        let reservations = [(morning, morning.addingMinutes(30)), (morning.addingMinutes(20), morning.addingHours(1)), (morning.addingHours(2), morning.addingHours(3))]
        XCTAssertEqual(RecoverySlots.firstFit(morning, morning.addingHours(4), 60, reservations), morning.addingHours(1))
        XCTAssertNil(RecoverySlots.firstFit(morning, morning.addingHours(2), 61, reservations))
        XCTAssertEqual(RecoverySlots.firstFit(morning.addingTimeInterval(1), morning.addingMinutes(20), 10, []), morning.addingMinutes(5))
        XCTAssertFalse(RecoverySlots.overlaps(morning, morning.addingMinutes(30), morning.addingMinutes(30), morning.addingHours(1)))
        XCTAssertFalse(PendingFocusSegment.uncertainGap(morning, morning.addingTimeInterval(1), 1))
        XCTAssertTrue(PendingFocusSegment.uncertainGap(morning, morning.addingHours(1), 3600))
        XCTAssertTrue(PendingFocusSegment.uncertainGap(morning, morning.addingTimeInterval(8), 1))
        XCTAssertTrue(PendingFocusSegment.uncertainGap(morning, morning.addingTimeInterval(-1), 1))
    }

    func testFocusRecoveryJournal() throws {
        let morning = local(2026, 12, 19, 9)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("focus-core-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let path = temp.appendingPathComponent("focus-recovery.json")
        let journal = FocusRecoveryJournal(url: path)
        let pending = PendingFocusSegment(id: "SEG-A", start: morning, targetEnd: morning.addingMinutes(25), observedUntil: morning, subject: "math", title: "practice", taskId: "TASK", stepId: "STEP")
        try journal.write(pending)
        XCTAssertEqual(try journal.read(), pending)
        let checked = pending.observe(morning.addingTimeInterval(10))
        try journal.write(checked)
        XCTAssertEqual(try FocusRecoveryJournal(url: path).read(), checked)
        XCTAssertEqual(checked.observe(morning.addingTimeInterval(3)), checked)
        XCTAssertEqual(checked.observe(morning.addingHours(3)).observedUntil, pending.targetEnd)
        var other = pending
        other.id = "SEG-B"
        XCTAssertThrowsError(try journal.write(other))
        XCTAssertEqual(try journal.read(), checked)
        try FileManager.default.createDirectory(atPath: path.path + ".tmp", withIntermediateDirectories: true)
        XCTAssertThrowsError(try journal.write(checked.observe(morning.addingTimeInterval(15))))
        XCTAssertEqual(try journal.read(), checked)
        try FileManager.default.removeItem(atPath: path.path + ".tmp")
        XCTAssertThrowsError(try journal.clear("SEG-B"))
        XCTAssertEqual(try journal.read(), checked)
        try journal.clear("SEG-A")
        try journal.clear("SEG-A")
        XCTAssertNil(try journal.read())
        try Data("{ damaged".utf8).write(to: path)
        XCTAssertThrowsError(try journal.write(pending))
        XCTAssertEqual(try String(contentsOf: path, encoding: .utf8), "{ damaged")
        let preserved = try journal.archive()
        XCTAssertNotNil(preserved)
        if let preserved {
            XCTAssertEqual(try String(contentsOf: preserved, encoding: .utf8), "{ damaged")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
    }

    func testFullBackup() throws {
        let day = local(2026, 12, 19, 6)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("focus-backup-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let full = FullBackup(directory: root)
        try "[]".write(to: root.appendingPathComponent("tasks.json"), atomically: true, encoding: .utf8)
        try "{\"AskActualDuration\":true}".write(to: root.appendingPathComponent("preferences.json"), atomically: true, encoding: .utf8)
        try "light".write(to: root.appendingPathComponent("theme.txt"), atomically: true, encoding: .utf8)
        let first = try full.create(day, "manual")
        try "dark".write(to: root.appendingPathComponent("theme.txt"), atomically: true, encoding: .utf8)
        try "new recovery".write(to: root.appendingPathComponent("focus-recovery.json"), atomically: true, encoding: .utf8)
        try full.stage(first, day.addingTimeInterval(1))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("theme.txt"), encoding: .utf8), "dark")
        XCTAssertTrue(full.backups().contains { $0.lastPathComponent.hasSuffix("-before-restore") })
        try full.applyPending()
        try full.applyPending()
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("theme.txt"), encoding: .utf8), "light")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("focus-recovery.json").path))
        for i in 0..<9 {
            try full.daily(day.addingDays(i))
        }
        try full.daily(day.addingDays(8).addingHours(1))
        XCTAssertEqual(full.backups().filter { $0.lastPathComponent.hasSuffix("-daily") }.count, 7)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
    }

    func testTimetableGeometry() {
        let weekStart = local(2026, 12, 21)
        XCTAssertEqual(TimetableGeometry.displayDay(weekStart.addingDays(1).addingHours(8), 540), weekStart)
        let slots = [
            (weekStart.addingHours(10), weekStart.addingHours(11)),
            (weekStart.addingHours(10.5), weekStart.addingHours(12)),
            (weekStart.addingHours(12), weekStart.addingHours(13)),
            (weekStart.addingDays(1).addingHours(8), weekStart.addingDays(1).addingHours(10))
        ]
        let layout = TimetableGeometry.layout(slots, weekStart, 540)
        XCTAssertTrue(layout.filter { $0.index < 2 }.allSatisfy { $0.lanes == 2 })
        XCTAssertEqual(layout.filter { $0.index == 2 }.count, 1)
        XCTAssertEqual(layout.first { $0.index == 2 }?.lanes, 1)
        XCTAssertEqual(layout.filter { $0.index == 3 }.count, 2)
        XCTAssertTrue(layout.contains { $0.index == 3 && $0.day == 0 && $0.end == 1440 })
        XCTAssertTrue(layout.contains { $0.index == 3 && $0.day == 1 && $0.start == 0 })
        let dragged = TimetableGeometry.move(weekStart.addingHours(10), weekStart.addingHours(11), dayDelta: 1, minuteDelta: 17, resize: false)
        XCTAssertEqual(dragged.start, weekStart.addingDays(1).addingHours(10).addingMinutes(15))
        XCTAssertEqual(dragged.end.timeIntervalSince(dragged.start), 3600)
        let resized = TimetableGeometry.move(weekStart.addingHours(10), weekStart.addingHours(11), dayDelta: 0, minuteDelta: -120, resize: true)
        XCTAssertEqual(resized.end.timeIntervalSince(resized.start), 300)
    }

    func testSleepOccurrencesForTimetable() {
        let sleepDay = local(2026, 12, 21)
        var sleep = UnavailableBlock(title: "취침", days: Array(0...6), startMinute: 23 * 60 + 30, endMinute: 8 * 60 + 30)
        let day06 = sleepDay.addingHours(6)
        let occurrences = AvailabilityOccurrences.forTimetable([sleep], day06, day06.addingDays(7))
        let sundayTail = occurrences.first { $0.start == sleepDay.addingDays(-1).addingHours(23.5) }
        let mondaySleep = occurrences.first { $0.start == sleepDay.addingHours(23.5) }
        XCTAssertEqual(sundayTail?.end, sleepDay.addingHours(8.5))
        XCTAssertEqual(mondaySleep?.end, sleepDay.addingDays(1).addingHours(8.5))
        guard let monday = mondaySleep else { return XCTFail("missing occurrence") }
        let overnight = TimetableGeometry.layout([(monday.start, monday.end)], sleepDay, 540)
        XCTAssertEqual(overnight.count, 1)
        XCTAssertEqual(overnight.first?.day, 0)
        XCTAssertEqual(overnight.first.map { $0.end - $0.start }, 540)
        let clipped = TimetableGeometry.layout([(monday.start, monday.end)], sleepDay, 360)
        XCTAssertEqual(clipped.count, 2)
        XCTAssertEqual(clipped[0].end, 1440)
        XCTAssertEqual(clipped[0].start, 1050)
        XCTAssertEqual(clipped[1].start, 0)
        XCTAssertEqual(clipped[1].end, 150)
        var separate = [
            UnavailableBlock(title: "취침", date: sleepDay, startMinute: 1410, endMinute: 1440),
            UnavailableBlock(title: "취침", date: sleepDay.addingDays(1), startMinute: 0, endMinute: 510)
        ]
        let combined = AvailabilityOccurrences.forTimetable(separate, sleepDay, sleepDay.addingDays(2))
        XCTAssertEqual(combined.count, 1)
        XCTAssertEqual(combined.first?.start, monday.start)
        XCTAssertEqual(combined.first?.end, monday.end)
        separate[1].title = "수업"
        XCTAssertEqual(AvailabilityOccurrences.forTimetable(separate, sleepDay, sleepDay.addingDays(2)).count, 2)
        separate[1].title = "취침"
        separate[1].startMinute = 15
        XCTAssertEqual(AvailabilityOccurrences.forTimetable(separate, sleepDay, sleepDay.addingDays(2)).count, 2)
        sleep.bedtimeOverrides = [Fmt.dayKey.string(from: sleepDay): sleepDay.addingDays(1).addingHours(1)]
        let shifted = AvailabilityOccurrences.forTimetable([sleep], day06, day06.addingDays(1))
        XCTAssertTrue(shifted.contains { $0.start == sleepDay.addingDays(1).addingHours(1) && $0.end == sleepDay.addingDays(1).addingHours(8.5) })
        XCTAssertFalse(shifted.contains { $0.start == monday.start })
        sleep.bedtimeOverrides = [Fmt.dayKey.string(from: sleepDay): sleepDay.addingDays(1).addingHours(10)]
        XCTAssertFalse(AvailabilityOccurrences.forTimetable([sleep], day06, day06.addingDays(1)).contains { $0.start >= sleepDay })
    }

    func testRecommendationGeometryAndLifeNames() {
        let geoDay = local(2026, 12, 21)
        let yesterday = RecommendationGeometry.past(geoDay.addingDays(-1), geoDay.addingHours(10))
        XCTAssertEqual(yesterday.map { $0.end.timeIntervalSince($0.start) / 60 }, 1020)
        let partial = RecommendationGeometry.past(geoDay, geoDay.addingHours(10).addingMinutes(17))
        XCTAssertEqual(partial.map { $0.end.timeIntervalSince($0.start) / 60 }, 257)
        XCTAssertNil(RecommendationGeometry.past(geoDay, geoDay.addingHours(2)))
        let merged = RecommendationGeometry.merge([
            RecommendationGeometry.Block(start: geoDay.addingHours(17), end: geoDay.addingHours(19), title: "알바"),
            RecommendationGeometry.Block(start: geoDay.addingHours(19), end: geoDay.addingHours(22), title: "알바")
        ])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first.map { $0.end.timeIntervalSince($0.start) / 60 }, 300)
        XCTAssertEqual(LifeNameRules.suggest("우체국 들리기"), true)
        XCTAssertEqual(LifeNameRules.suggest("일반물리학 공부"), false)
        XCTAssertNil(LifeNameRules.suggest("확인"))
    }

    func testDisplayRules() {
        XCTAssertEqual(DisplayRules.riskBadgeColor(critical: 1, tight: 4), "UrgencyRed")
        XCTAssertEqual(DisplayRules.riskBadgeColor(critical: 0, tight: 4), "RiskAmber")
        XCTAssertEqual(DisplayRules.riskBadgeColor(critical: 0, tight: 0), "UrgencyGreen")
        XCTAssertEqual(DisplayRules.batteryColorKey(1, countdown: true), "UrgencyGreen")
        XCTAssertEqual(DisplayRules.batteryColorKey(7.0 / 30, countdown: true), "UrgencyOrange")
        XCTAssertEqual(DisplayRules.batteryColorKey(2.0 / 30, countdown: true), "UrgencyRed")
        XCTAssertEqual(DisplayRules.batteryColorKey(0.1, countdown: false), "UrgencyRed")
        XCTAssertEqual(DisplayRules.batteryColorKey(0.5, countdown: false), "UrgencyOrange")
        XCTAssertEqual(DisplayRules.batteryColorKey(1, countdown: false), "UrgencyGreen")
        let countdown = DisplayRules.fillRect(width: 100, level: 0.4, fromRight: true)
        XCTAssertEqual(countdown.x, 60, accuracy: 1e-6)
        XCTAssertEqual(countdown.width, 40, accuracy: 1e-6)
        let progress = DisplayRules.fillRect(width: 100, level: 0.7, fromRight: false)
        XCTAssertEqual(progress.x, 0)
        XCTAssertEqual(progress.width, 70, accuracy: 1e-6)
        XCTAssertEqual(DisplayRules.fillRect(width: 100, level: 0, fromRight: true).x, 100)
        XCTAssertEqual(DisplayRules.fillRect(width: 100, level: 2, fromRight: true).width, 100)
        XCTAssertEqual(DisplayRules.countdown(65), "01:05")
        XCTAssertEqual(DisplayRules.countdown(3661), "01:01:01")
    }

    func testPreferencesNormalisation() throws {
        let json = #"{"FocusMinutes":500,"BreakMinutes":0,"CoachIntervalMinutes":5,"StartWaitMinutes":9999,"Opacity":0.1,"ExtremeMode":true,"UnavailableBlocks":[{"Title":"","Days":[1],"StartMinute":0,"EndMinute":60},{"Title":"수업","Days":[1],"StartMinute":540,"EndMinute":600}],"ActiveTermId":"missing","CoachRecentMessages":["a"," ","b"]}"#
        let p = try DataStore.readPreferences(Data(json.utf8))
        XCTAssertEqual(p.focusMinutes, 120)
        XCTAssertEqual(p.breakMinutes, 1)
        XCTAssertEqual(p.coachIntervalMinutes, 15)
        XCTAssertEqual(p.startWaitMinutes, 1440)
        XCTAssertEqual(p.opacity, 0.55, accuracy: 1e-9)
        XCTAssertEqual(p.unavailableBlocks.count, 1)
        XCTAssertNil(p.activeTermId)
        XCTAssertEqual(p.coachRecentMessages, ["a", "b"])
        XCTAssertEqual(p.raw["ExtremeMode"], .bool(true))
        XCTAssertFalse(p.miniWidget)
        let bad = #"{"FocusRecords":[{"Id":"x","Start":"2026-12-21T10:00:00","End":"2026-12-21T09:00:00"}]}"#
        XCTAssertThrowsError(try DataStore.readPreferences(Data(bad.utf8)))
    }
}

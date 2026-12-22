import Foundation
import XCTest
@testable import FocusCore

// FOCUS Mac 1.0.9 — same cases as the Windows FocusCore.Tests (V170, V174, V175).
final class Port109Tests: XCTestCase {
    private let base = Date().startOfDay.addingDays(3)

    func testGapsSkipBusyAndShortTime() {
        let open = base.addingHours(9)
        let close = base.addingHours(18)
        let busy: [(start: Date, end: Date)] = [(base.addingHours(10), base.addingHours(12)), (base.addingHours(12).addingMinutes(10), base.addingHours(13))]
        let gaps = SeatPlanner.gaps(open: open, close: close, minutes: 60, busy: busy)
        XCTAssertEqual(gaps.count, 2) // 09–10 and 13–18; the 10-minute hole is dropped
        XCTAssertEqual(gaps[0].start, open)
        XCTAssertTrue(gaps[0].fits)
        XCTAssertEqual(gaps[1].start, base.addingHours(13))
        XCTAssertEqual(gaps[1].minutes, 300)
    }

    func testFitSnapsInsideTheGap() {
        let gap = SeatPlanner.Gap(start: base.addingHours(13), end: base.addingHours(15), fits: true)
        XCTAssertEqual(SeatPlanner.fit(gap, wanted: base.addingHours(14).addingMinutes(54), minutes: 60), base.addingHours(14))
        XCTAssertEqual(SeatPlanner.fit(gap, wanted: base.addingHours(12), minutes: 60), base.addingHours(13))
        XCTAssertNil(SeatPlanner.fit(SeatPlanner.Gap(start: gap.start, end: gap.end, fits: false), wanted: gap.start, minutes: 60))
    }

    func testStarsPreferAfternoonCenterAndOnePerDay() {
        let day = SeatPlanner.DayInfo(day: base, gaps: [
            SeatPlanner.Gap(start: base.addingHours(7), end: base.addingHours(11), fits: true),
            SeatPlanner.Gap(start: base.addingHours(14), end: base.addingHours(18), fits: true),
        ], wake: base.addingHours(7), load: 0, goal: 0)
        let stars = SeatPlanner.stars([day], minutes: 60, cutoff: nil, exam: false)
        XCTAssertEqual(stars.count, 1)
        XCTAssertEqual(stars[0].start, base.addingHours(15).addingMinutes(30)) // centered in 14–18
        XCTAssertTrue(stars[0].why.contains("오후"))
    }

    func testStarsPreferTheDayBeforeTheDeadline() {
        let gaps = { (d: Date) in [SeatPlanner.Gap(start: d.addingHours(14), end: d.addingHours(18), fits: true)] }
        let days = [SeatPlanner.DayInfo(day: base, gaps: gaps(base), wake: nil, load: 0, goal: 0),
                    SeatPlanner.DayInfo(day: base.addingDays(1), gaps: gaps(base.addingDays(1)), wake: nil, load: 0, goal: 0)]
        let stars = SeatPlanner.stars(days, minutes: 60, cutoff: base.addingDays(1).addingHours(23), exam: true)
        XCTAssertEqual(stars.first?.start.startOfDay, base)
    }

    func testNightCareConcernAndShortSleep() {
        func night(_ offset: Int, bed: Double, wake: Double) -> NightRecord {
            let day = base.addingDays(offset)
            return NightRecord(day: day, bedtime: day.addingDays(1).addingHours(bed), originalBedtime: nil, originalWake: day.addingDays(1).addingHours(wake), wake: nil)
        }
        let nights = [night(-1, bed: 3, wake: 7), night(-2, bed: 2, wake: 8)]
        let concern = NightCare.check(nights, base)
        XCTAssertEqual(concern.lastWeek, 2)
        XCTAssertTrue(concern.backToBack)
        XCTAssertEqual(concern.level, 2)
        let morning = NightCare.morning(nights, base)
        XCTAssertNotNil(morning)
        XCTAssertTrue(morning!.title.contains("03:00"))
        XCTAssertNil(NightCare.morning([], base))
    }

    func testDetectLateNightFromFocusRecords() {
        let sleep = UnavailableBlock(title: "취침", days: Array(0...6), startMinute: 1380, endMinute: 420)
        let late = FocusRecord(taskId: nil, stepId: nil, start: base.addingDays(1).addingHours(1), end: base.addingDays(1).addingHours(2).addingMinutes(30),
                               title: "공부", subject: "", manual: false)
        let normal = FocusRecord(taskId: nil, stepId: nil, start: base.addingDays(1).addingHours(21), end: base.addingDays(1).addingHours(22),
                                 title: "공부", subject: "", manual: false)
        let found = NightCare.detect([late, normal], [sleep], from: base.addingDays(-1), to: base.addingDays(3))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].day, base)
        XCTAssertTrue(found[0].auto)
        let merged = NightCare.merge([NightRecord(day: base, bedtime: base.addingDays(1).addingHours(3), originalBedtime: nil, originalWake: nil, wake: nil)], found)
        XCTAssertEqual(merged.count, 1)
        XCTAssertFalse(merged[0].auto)
    }

    func testFontChoiceIsStoredLikeWindows() {
        var p = Preferences()
        XCTAssertEqual(p.fontChoice, "")
        p.fontChoice = "pretendard"
        XCTAssertEqual(Preferences(raw: p.raw).fontChoice, "pretendard")
    }

    func testMenuBarTextFitsAndShortens() {
        XCTAssertEqual(MenuBarText.cells(0.62), "▮▮▮▯▯")
        XCTAssertEqual(MenuBarText.until(80 * 60), "1:20")
        XCTAssertEqual(MenuBarText.until(35 * 60), "35분")
        XCTAssertEqual(MenuBarText.short("선형대수학 과제 4번 풀이", 8), "선형대수학 과…")
        XCTAssertEqual(MenuBarText.fit(["이 줄은 스물여섯 글자를 훨씬 넘어가는 아주 긴 메뉴 막대 문장", "짧은 줄"]), "짧은 줄")
        XCTAssertEqual(MenuBarText.fit(["가", "나"]), "가")
    }
}

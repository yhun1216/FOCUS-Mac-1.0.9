import Foundation
import XCTest
@testable import FocusCore

final class Port107Tests: XCTestCase {
    func testWeekdayGoalsRoundTrip() {
        let day = Date().startOfDay
        var p = Preferences()
        p.dailyGoalMinutes = 180
        p.weekdayGoals = [Preferences.weekdayKeys[day.dotNetWeekday]: 90]
        XCTAssertEqual(p.goalFor(day), 90)
        XCTAssertEqual(p.goalFor(day.addingDays(1)), 180)
        XCTAssertEqual(Preferences(raw: p.raw).goalFor(day), 90)
    }
    func testNightOverridesDoNotChangeRecurringRule() {
        let d = Date().startOfDay
        let block = UnavailableBlock(title: "취침", days: Array(0...6), startMinute: 1380, endMinute: 420)
        let bed = d.addingDays(1).addingHours(2)
        let wake = d.addingDays(1).addingHours(9)
        let shifted = NightMode.plan([block], day: d, bedtime: bed, wake: wake)
        XCTAssertEqual(shifted[0].startMinute, 1380)
        XCTAssertEqual(shifted[0].endMinute, 420)
        XCTAssertTrue(block.bedtimeOverrides.isEmpty)
        XCTAssertTrue(AvailabilityOccurrences.between(shifted, d, d.addingDays(2)).contains { $0.start == bed && $0.end == wake })
        let record = NightRecord(day: d, bedtime: bed, originalBedtime: nil, originalWake: nil, wake: wake)
        let reset = NightMode.remove(shifted, record)
        XCTAssertTrue(reset[0].bedtimeOverrides.isEmpty)
        XCTAssertTrue(reset[0].wakeOverrides.isEmpty)
    }
    func testCompressedAxisRoundTrip() {
        let axis = TimetableAxis(compressed: [0, 1, 22, 23])
        for minute in stride(from: 0.0, through: 1440.0, by: 5.0) {
            XCTAssertEqual(axis.minute(axis.position(minute)), minute, accuracy: 0.00001)
        }
        XCTAssertLessThan(axis.length, 1440)
    }
}

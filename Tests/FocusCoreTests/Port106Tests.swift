import Foundation
import XCTest
@testable import FocusCore

final class Port106Tests: XCTestCase {
    func testNotesPreserveMinusSigns() {
        XCTAssertEqual(NotesBook.lines("- -5V\n-3.14\n• 과제\n* 공부\n"), ["-5V","-3.14","과제","공부"])
        var task = TaskItem(raw: JSONObject())
        let at = Date(timeIntervalSince1970: 2000000)
        task.updateNotes("새 메모", now: at)
        XCTAssertEqual(task.notes, "새 메모")
        XCTAssertNotNil(task.notesUpdatedAt)
        task.updateNotes("")
        XCTAssertNil(task.notesUpdatedAt)
    }
    func testSeatsGroupAvailableStarts() {
        let day = Date().startOfDay
        let seats = SeatOptions.build(day: day, minutes: 60) { at in
            at >= day.addingHours(9) && at <= day.addingHours(10)
        }
        XCTAssertEqual(seats.count, 1)
        XCTAssertEqual(seats.first?.suggested, day.addingMinutes(570))
        XCTAssertEqual(seats.first?.end, day.addingHours(11))
    }
    func testClockBoundary() {
        let base = Date(timeIntervalSince1970: 2000000)
        let samples: [CourseClock.Sample] = [
            .init(sent: base.addingTimeInterval(-0.15), received: base.addingTimeInterval(-0.05), server: base.addingTimeInterval(-1)),
            .init(sent: base.addingTimeInterval(0.05), received: base.addingTimeInterval(0.15), server: base)
        ]
        XCTAssertEqual(CourseClock.offset(samples), 0)
        XCTAssertNil(CourseClock.offset([samples[0]]))
    }
}

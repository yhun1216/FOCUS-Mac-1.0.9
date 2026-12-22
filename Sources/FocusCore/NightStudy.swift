import Foundation

/// Late study is inferred only from logged focus. No claim of measured sleep.
public enum NightStudy {
    public struct Entry: Identifiable {
        public let day: Date
        public let lastEnd: Date
        public var id: Date { day }
    }
    public static func detect(_ records: [FocusRecord], from: Date, to: Date) -> [Entry] {
        var days: [Date: Date] = [:]
        for r in records where r.end > r.start {
            let day = StudyTime.studyDay(r.end.addingTimeInterval(-1))
            let threshold = day.addingDays(1).addingHours(2)
            let wake = day.addingDays(1).addingHours(6)
            guard day >= from.startOfDay, day <= to.startOfDay,
                r.end > threshold, r.start < wake else { continue }
            let end = min(r.end, wake)
            days[day] = max(days[day] ?? end, end)
        }
        return days.map { Entry(day: $0.key, lastEnd: $0.value) }.sorted { $0.day < $1.day }
    }
}

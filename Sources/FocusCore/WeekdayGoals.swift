import Foundation

extension Preferences {
    public static let weekdayKeys = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    public var weekdayGoals: [String: Int] {
        get {
            var values: [String: Int] = [:]
            for pair in raw["WeekdayGoals"]?.objectValue?.pairs ?? [] {
                if Self.weekdayKeys.contains(pair.key), let n = pair.value.intValue, (1...1440).contains(n) { values[pair.key] = n }
            }
            return values
        }
        set {
            raw["WeekdayGoals"] = .object(JSONObject(newValue.filter { Self.weekdayKeys.contains($0.key) && (1...1440).contains($0.value) }.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .int(Int64($0.value))) }))
        }
    }
    public func goalFor(_ day: Date) -> Int {
        weekdayGoals[Self.weekdayKeys[DotNetDate.calendar.component(.weekday, from: day) - 1]] ?? dailyGoalMinutes
    }
    public var maxGoal: Int {
        Self.weekdayKeys.map { weekdayGoals[$0] ?? dailyGoalMinutes }.max() ?? dailyGoalMinutes
    }
}

extension TaskItem {
    public var examAutoDone: Bool {
        get { raw.bool("ExamAutoDone") ?? false }
        set { raw.setBool("ExamAutoDone", newValue) }
    }
    public func examCanAutoComplete(_ now: Date) -> Bool {
        effectiveKind == TaskKinds.exam && !isCompleted && !archived && !removedFromSchedule && !examAutoDone && deadline != .distantPast && deadline <= now
    }
}

import Foundation

extension UnavailableBlock {
    public var wakeOverrides: [String: Date] {
        get {
            var result: [String: Date] = [:]
            for pair in raw["WakeOverrides"]?.objectValue?.pairs ?? [] {
                if let s = pair.value.stringValue, let date = DotNetDate.parse(s) { result[pair.key] = date }
            }
            return result
        }
        set {
            raw["WakeOverrides"] = .object(JSONObject(newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .string(DotNetDate.format($0.value))) }))
        }
    }
    public var collapseInTimetable: Bool? {
        get { raw.bool("CollapseInTimetable") }
        set { raw["CollapseInTimetable"] = newValue.map { .bool($0) } ?? .null }
    }
    public var isSleep: Bool {
        collapseInTimetable ?? isNamedSleep
    }
    public var isNamedSleep: Bool {
        ["취침", "수면", "잠자", "자는", "sleep", "bedtime"].contains { title.lowercased().contains($0) }
    }
}

public struct NightRecord: Identifiable, Equatable {
    public var raw: JSONObject
    /// Windows 1.7.5: found from focus records, never saved. 밤샘 mode records win for the same night.
    public var auto = false
    public var day: Date { raw.date("Day") ?? .distantPast }
    public var id: Date { day }
    public var bedtime: Date { raw.date("Bedtime") ?? .distantPast }
    public var originalBedtime: Date? { raw.date("OriginalBedtime") }
    public var originalWake: Date? { raw.date("OriginalWake") }
    public var wake: Date? { raw.date("Wake") }
    public var notified: Bool {
        get { raw.bool("Notified") ?? false }
        set { raw.setBool("Notified", newValue) }
    }
    public init(raw: JSONObject) { self.raw = raw }
    public init(day: Date, bedtime: Date, originalBedtime: Date?, originalWake: Date?, wake: Date?) {
        raw = JSONObject()
        raw.setOptionalDate("Day", day.startOfDay)
        raw.setOptionalDate("Bedtime", bedtime)
        raw.setOptionalDate("OriginalBedtime", originalBedtime)
        raw.setOptionalDate("OriginalWake", originalWake)
        raw.setOptionalDate("Wake", wake)
        raw.setBool("Notified", false)
    }
}

extension Preferences {
    public var allNighters: [NightRecord] {
        get { raw.objects("AllNighters").map(NightRecord.init(raw:)).filter { $0.day != .distantPast && $0.bedtime != .distantPast } }
        set { raw.setObjects("AllNighters", newValue.map(\.raw)) }
    }
    public func nightFor(_ day: Date) -> NightRecord? { allNighters.first { $0.day.startOfDay == day.startOfDay } }
}

public enum NightMode {
    public static func remove(_ blocks: [UnavailableBlock], _ record: NightRecord) -> [UnavailableBlock] {
        blocks.map { block in
            var b = block
            b.bedtimeOverrides = b.bedtimeOverrides.filter { $0.value != record.bedtime }
            if let wake = record.wake { b.wakeOverrides = b.wakeOverrides.filter { $0.value != wake } }
            return b
        }
    }

    public static func normalSleep(_ blocks: [UnavailableBlock], day: Date) -> AvailabilityOccurrences.Occurrence? {
        let occurrences = AvailabilityOccurrences.forTimetable(blocks.filter(\.isNamedSleep), day.addingHours(18), day.addingDays(1).addingHours(12))
        return occurrences.first { $0.end > day.addingDays(1) }
    }

    public static func plan(_ blocks: [UnavailableBlock], day: Date, bedtime: Date, wake: Date?) -> [UnavailableBlock] {
        var copy = blocks
        guard let normal = normalSleep(blocks, day: day) else { return copy }
        for i in copy.indices where copy[i].isNamedSleep {
            let block = copy[i]
            for d in [day.startOfDay, day.startOfDay.addingDays(1)] where block.matches(d) {
                let start = d.addingMinutes(block.startMinute)
                let end = d.addingMinutes(block.endMinute + (block.endMinute < block.startMinute ? 1440 : 0))
                guard start < normal.end, end > normal.start else { continue }
                let key = Fmt.dayKey.string(from: d)
                if bedtime > start { copy[i].bedtimeOverrides[key] = bedtime }
                if let wake, end == normal.end, wake > end { copy[i].wakeOverrides[key] = wake }
            }
        }
        return copy
    }
}

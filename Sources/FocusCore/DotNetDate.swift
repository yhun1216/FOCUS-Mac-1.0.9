import Foundation

/// Reads and writes System.Text.Json DateTime / TimeSpan strings.
/// Windows writes local times as "2026-12-21T09:00:00+09:00" (or without offset)
/// and the empty DateTime as "0001-01-01T00:00:00". All app logic works with
/// local wall-clock time, exactly like the Windows build.
public enum DotNetDate {
    public static let defaultString = "0001-01-01T00:00:00"

    public static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "ko_KR")
        return c
    }()

    private static var parseCache: [String: Date] = [:]
    private static let parseLock = NSLock()

    /// Returns nil for the .NET default value, empty strings or unreadable text.
    /// Results are cached: model getters parse the same strings repeatedly.
    public static func parse(_ text: String) -> Date? {
        parseLock.lock()
        if let hit = parseCache[text] {
            parseLock.unlock()
            return hit
        }
        parseLock.unlock()
        let value = parseUncached(text)
        if let value {
            parseLock.lock()
            if parseCache.count > 50_000 {
                parseCache.removeAll(keepingCapacity: true)
            }
            parseCache[text] = value
            parseLock.unlock()
        }
        return value
    }

    static func parseUncached(_ text: String) -> Date? {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s.hasPrefix("0001-01-01") {
            return nil
        }
        let chars = Array(s)
        func num(_ from: Int, _ len: Int) -> Int? {
            guard from + len <= chars.count else { return nil }
            return Int(String(chars[from..<(from + len)]))
        }
        guard let year = num(0, 4), chars.count >= 10, chars[4] == "-", chars[7] == "-",
              let month = num(5, 2), let day = num(8, 2) else {
            return nil
        }
        var hour = 0
        var minute = 0
        var second = 0
        var nanos = 0
        var idx = 10
        if idx < chars.count, chars[idx] == "T" || chars[idx] == " " {
            guard let h = num(idx + 1, 2), let m = num(idx + 4, 2) else { return nil }
            hour = h
            minute = m
            idx += 6
            if idx < chars.count, chars[idx] == ":" {
                guard let sec = num(idx + 1, 2) else { return nil }
                second = sec
                idx += 3
            }
            if idx < chars.count, chars[idx] == "." {
                idx += 1
                var digits = ""
                while idx < chars.count, chars[idx].isNumber {
                    digits.append(chars[idx])
                    idx += 1
                }
                let padded = String((digits + "000000000").prefix(9))
                nanos = Int(padded) ?? 0
            }
        }
        var offsetSeconds: Int? = nil
        if idx < chars.count {
            if chars[idx] == "Z" {
                offsetSeconds = 0
            } else if chars[idx] == "+" || chars[idx] == "-" {
                let sign = chars[idx] == "-" ? -1 : 1
                guard let oh = num(idx + 1, 2) else { return nil }
                var om = 0
                if idx + 3 < chars.count {
                    let mIdx = chars[idx + 3] == ":" ? idx + 4 : idx + 3
                    om = num(mIdx, 2) ?? 0
                }
                offsetSeconds = sign * (oh * 3600 + om * 60)
            }
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        comps.nanosecond = 0
        let fraction = Double(nanos) / 1_000_000_000
        if let offsetSeconds {
            comps.timeZone = TimeZone(secondsFromGMT: offsetSeconds)
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? .current
            return utc.date(from: comps)?.addingTimeInterval(fraction)
        }
        return calendar.date(from: comps)?.addingTimeInterval(fraction)
    }

    /// Local time with offset, like a .NET DateTime of Kind Local.
    public static func format(_ date: Date?) -> String {
        guard let date else { return defaultString }
        // Milliseconds only: parse(format(d)) and format(parse(format(d))) are stable,
        // which the close checkpoint comparison (DayCloseTaskState.same) relies on.
        let t = date.timeIntervalSince1970
        let whole = t.rounded(.down)
        var ms = Int(((t - whole) * 1000).rounded())
        var base = Date(timeIntervalSince1970: whole)
        if ms >= 1000 {
            ms -= 1000
            base = base.addingTimeInterval(1)
        }
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: base)
        var s = String(format: "%04d-%02d-%02dT%02d:%02d:%02d", c.year ?? 1, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        if ms > 0 {
            var frac = String(format: "%03d", ms)
            while frac.hasSuffix("0") {
                frac.removeLast()
            }
            s += "." + frac
        }
        let offset = calendar.timeZone.secondsFromGMT(for: base)
        let sign = offset < 0 ? "-" : "+"
        let a = abs(offset)
        s += sign + String(format: "%02d:%02d", a / 3600, (a % 3600) / 60)
        return s
    }

    /// TimeSpan "hh:mm:ss" or "d.hh:mm:ss.fffffff" → seconds.
    public static func parseTimeSpan(_ text: String) -> Int? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        var negative = false
        if s.hasPrefix("-") {
            negative = true
            s.removeFirst()
        }
        var days = 0
        let parts = s.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return nil }
        var hourPart = parts[0]
        if let dot = hourPart.firstIndex(of: ".") {
            days = Int(hourPart[..<dot]) ?? 0
            hourPart = String(hourPart[hourPart.index(after: dot)...])
        }
        guard let h = Int(hourPart), let m = Int(parts[1]) else { return nil }
        var sec = 0
        if parts.count >= 3 {
            let secText = parts[2].split(separator: ".").first.map(String.init) ?? "0"
            sec = Int(secText) ?? 0
        }
        let total = days * 86400 + h * 3600 + m * 60 + sec
        return negative ? -total : total
    }

    public static func formatTimeSpan(_ seconds: Int) -> String {
        let neg = seconds < 0
        let a = abs(seconds)
        let days = a / 86400
        let rest = a % 86400
        var s = String(format: "%02d:%02d:%02d", rest / 3600, (rest % 3600) / 60, rest % 60)
        if days > 0 {
            s = "\(days)." + s
        }
        return neg ? "-" + s : s
    }
}

// MARK: - Calendar helpers (local wall clock)

public extension Date {
    var startOfDay: Date {
        DotNetDate.calendar.startOfDay(for: self)
    }

    func addingDays(_ n: Int) -> Date {
        DotNetDate.calendar.date(byAdding: .day, value: n, to: self) ?? self.addingTimeInterval(Double(n) * 86400)
    }

    func addingMinutes(_ n: Int) -> Date {
        self.addingTimeInterval(Double(n) * 60)
    }

    /// Seconds since local midnight.
    var secondsOfDay: Int {
        Int(self.timeIntervalSince(startOfDay))
    }

    /// Local midnight + seconds (DST-safe enough for schedule use).
    func atSecondsOfDay(_ seconds: Int) -> Date {
        let base = startOfDay
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return DotNetDate.calendar.date(bySettingHour: h, minute: m, second: s, of: base) ?? base.addingTimeInterval(Double(seconds))
    }

    /// 0 = Sunday … 6 = Saturday, matching .NET DayOfWeek.
    var dotNetWeekday: Int {
        DotNetDate.calendar.component(.weekday, from: self) - 1
    }

    func daysUntil(_ other: Date) -> Int {
        DotNetDate.calendar.dateComponents([.day], from: self.startOfDay, to: other.startOfDay).day ?? 0
    }

    func isSameDay(_ other: Date) -> Bool {
        DotNetDate.calendar.isDate(self, inSameDayAs: other)
    }

    /// .NET DateTime.Add(TimeSpan) for a number of seconds.
    func adding(seconds: Int) -> Date {
        self.addingTimeInterval(Double(seconds))
    }

    func addingHours(_ n: Double) -> Date {
        self.addingTimeInterval(n * 3600)
    }

    /// (self − other).TotalMinutes.
    func minutes(since other: Date) -> Double {
        self.timeIntervalSince(other) / 60
    }

    /// Seconds since midnight including fractions (TimeOfDay.TotalSeconds).
    var timeOfDaySeconds: Double {
        self.timeIntervalSince(startOfDay)
    }

    /// TimeOfDay.TotalMinutes.
    var timeOfDayMinutes: Double {
        timeOfDaySeconds / 60
    }

    /// Day of year (1-based), like DateTime.DayOfYear.
    var dayOfYear: Int {
        DotNetDate.calendar.ordinality(of: .day, in: .year, for: self) ?? 1
    }

    /// Second component (DateTime.Second).
    var secondComponent: Int {
        DotNetDate.calendar.component(.second, from: self)
    }
}

public func minDate(_ a: Date, _ b: Date) -> Date {
    a < b ? a : b
}

public func maxDate(_ a: Date, _ b: Date) -> Date {
    a > b ? a : b
}

public enum Fmt {
    private static func make(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.calendar = DotNetDate.calendar
        f.timeZone = .current
        f.dateFormat = pattern
        return f
    }

    public static let monthDayTime = make("MM.dd HH:mm")
    public static let monthDay = make("M월 d일 (E)")
    public static let fullDay = make("yyyy년 M월 d일 (E)")
    public static let time = make("HH:mm")
    public static let yearMonth = make("yyyy년 M월")
    public static let shortDay = make("M/d")
    public static let weekday = make("E")
    public static let stamp = make("yyyyMMdd-HHmmss-SSS")
    public static let dayKey = make("yyyy-MM-dd")
    /// "MM.dd"
    public static let md = make("MM.dd")
    /// "MM.dd ddd" e.g. "12.21 월"
    public static let mdWeekday = make("MM.dd E")
    /// "yyyy.MM.dd"
    public static let ymd = make("yyyy.MM.dd")
    /// "HH:mm:ss"
    public static let timeSeconds = make("HH:mm:ss")
    /// "MM.dd HH:mm:ss"
    public static let monthDayTimeSeconds = make("MM.dd HH:mm:ss")
    /// "yyyyMMdd"
    public static let compactDay = make("yyyyMMdd")
    /// "yyyyMMdd-HHmmss"
    public static let compactStamp = make("yyyyMMdd-HHmmss")
    /// "M월 d일 EEEE" (widget date line)
    public static let widgetDate = make("M월 d일 EEEE")

    public static func clock(_ seconds: Int?) -> String {
        guard let seconds else { return "" }
        let s = ((seconds % 86400) + 86400) % 86400
        return String(format: "%02d:%02d", s / 3600, (s % 3600) / 60)
    }

    /// "2시간 30분" style duration, like WorkloadPlan.Duration.
    public static func duration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m)분" }
        if m % 60 == 0 { return "\(m / 60)시간" }
        return "\(m / 60)시간 \(m % 60)분"
    }
}

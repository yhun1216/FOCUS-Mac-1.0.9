import Foundation

public extension Preferences {
    var courseClockOffsetMs: Int {
        get { min(60000, max(-60000, raw.int("CourseClockOffsetMs") ?? 0)) }
        set { raw.setInt("CourseClockOffsetMs", min(60000, max(-60000, newValue))) }
    }
    var courseClockUrl: String {
        get { raw.str("CourseClockUrl") ?? "" }
        set { raw.setStr("CourseClockUrl", newValue) }
    }
    var courseClockEnabled: Bool {
        get { raw.bool("MacCourseClockEnabled") ?? false }
        set { raw.setBool("MacCourseClockEnabled", newValue) }
    }
    var lastFocusTarget: String {
        get { raw.str("LastFocusTarget") ?? "" }
        set { raw.setStr("LastFocusTarget", newValue) }
    }
    var lastFocusStopwatch: Bool {
        get { raw.bool("LastFocusStopwatch") ?? false }
        set { raw.setBool("LastFocusStopwatch", newValue) }
    }
}
public enum CourseClock {
    public struct Sample {
        public let sent: Date, received: Date, server: Date
        public init(sent: Date, received: Date, server: Date) {
            self.sent = sent; self.received = received; self.server = server
        }
    }
    public static func offset(_ samples: [Sample]) -> Int? {
        var estimates: [Double] = []
        for (a, b) in zip(samples, samples.dropFirst()) {
            let delta = b.server.timeIntervalSince(a.server)
            guard delta > 0 && delta <= 1.5 else { continue }
            let x = a.sent.addingTimeInterval(a.received.timeIntervalSince(a.sent) / 2)
            let y = b.sent.addingTimeInterval(b.received.timeIntervalSince(b.sent) / 2)
            let gap = y.timeIntervalSince(x)
            guard gap > 0 && gap <= 0.4 else { continue }
            let correction = b.server.timeIntervalSince(x.addingTimeInterval(gap / 2)) * 1000
            if correction.isFinite && abs(correction) <= 60000 { estimates.append(correction) }
        }
        guard !estimates.isEmpty else { return nil }
        return Int(estimates.sorted()[estimates.count / 2].rounded())
    }
}

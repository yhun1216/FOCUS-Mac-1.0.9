import Foundation

/// preferences.json (Windows Preferences.cs). Every property reads/writes the raw
/// object so fields this build does not know about survive a save.
public struct Preferences: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject = JSONObject()) {
        self.raw = raw
    }

    // MARK: Widget appearance

    public var opacity: Double {
        get { raw.double("Opacity") ?? 1 }
        set { raw.setDouble("Opacity", clampD(newValue, 0.55, 1)) }
    }

    public var widgetWidth: Double {
        get { raw.double("WidgetWidth") ?? 680 }
        set { raw.setDouble("WidgetWidth", clampD(newValue, 420, 1600)) }
    }

    public var widgetHeight: Double {
        get { raw.double("WidgetHeight") ?? 210 }
        set { raw.setDouble("WidgetHeight", clampD(newValue, 110, 900)) }
    }

    public var customSize: Bool {
        get { raw.bool("CustomSize") ?? false }
        set { raw.setBool("CustomSize", newValue) }
    }

    /// Fold mode (접기).
    public var collapsed: Bool {
        get { raw.bool("Collapsed") ?? false }
        set { raw.setBool("Collapsed", newValue) }
    }

    public var miniWidget: Bool {
        get { raw.bool("MiniWidget") ?? false }
        set { raw.setBool("MiniWidget", newValue) }
    }

    /// Widget scope: 오늘 (true) / 전체 (false).
    public var todayOnly: Bool {
        get { raw.bool("TodayOnly") ?? true }
        set { raw.setBool("TodayOnly", newValue) }
    }

    public var hideFullscreen: Bool {
        get { raw.bool("HideFullscreen") ?? true }
        set { raw.setBool("HideFullscreen", newValue) }
    }

    public var titleSize: Double {
        get { raw.double("TitleSize") ?? 14 }
        set { raw.setDouble("TitleSize", clampD(newValue, 12, 24)) }
    }

    public var clockSize: Double {
        get { raw.double("ClockSize") ?? 18 }
        set { raw.setDouble("ClockSize", clampD(newValue, 14, 28)) }
    }

    public var remainingSize: Double {
        get { raw.double("RemainingSize") ?? 13 }
        set { raw.setDouble("RemainingSize", clampD(newValue, 11, 24)) }
    }

    public var monitorId: String {
        get { raw.str("MonitorId") ?? "" }
        set { raw.setStr("MonitorId", newValue) }
    }

    public var placements: [String: MonitorPlacement] {
        get {
            var d: [String: MonitorPlacement] = [:]
            for p in raw["Placements"]?.objectValue?.pairs ?? [] {
                if let o = p.value.objectValue { d[p.key] = MonitorPlacement(raw: o) }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .object($0.value.raw)) }
            raw["Placements"] = .object(JSONObject(pairs))
        }
    }

    // MARK: Availability

    /// Valid stored blocks (invalid ones are dropped by `normalize`).
    public var unavailableBlocks: [UnavailableBlock] {
        get { raw.objects("UnavailableBlocks").map(UnavailableBlock.init(raw:)).filter(\.isValid) }
        set { raw.setObjects("UnavailableBlocks", newValue.map(\.raw)) }
    }

    /// Preferences.EffectiveBlocks: stored blocks + blocking academic events.
    public var effectiveBlocks: [UnavailableBlock] {
        withEvents(unavailableBlocks)
    }

    /// Preferences.WithEvents.
    public func withEvents(_ blocks: [UnavailableBlock]) -> [UnavailableBlock] {
        let events = academicEvents
        if events.isEmpty { return blocks }
        return blocks + events.flatMap { $0.blocks() }
    }

    public mutating func appendBlock(_ block: UnavailableBlock) {
        var all = raw.objects("UnavailableBlocks")
        all.append(block.raw)
        raw.setObjects("UnavailableBlocks", all)
    }

    /// Removes the n-th valid block (the list the UI shows), keeping every other entry untouched.
    public mutating func removeBlock(atValidIndex index: Int) {
        var all = raw.objects("UnavailableBlocks")
        let valid = all.indices.filter { UnavailableBlock(raw: all[$0]).isValid }
        guard index >= 0, index < valid.count else { return }
        all.remove(at: valid[index])
        raw.setObjects("UnavailableBlocks", all)
    }

    // MARK: Alerts and study accounting

    public var alerts: Bool {
        get { raw.bool("Alerts") ?? true }
        set { raw.setBool("Alerts", newValue) }
    }

    public var freeFocusSessions: Int {
        get { raw.int("FreeFocusSessions") ?? 0 }
        set { raw.setInt("FreeFocusSessions", newValue) }
    }

    /// Legacy timer totals by study day "yyyy-MM-dd".
    public var focusMinutesByDay: [String: Int] {
        get {
            var d: [String: Int] = [:]
            for p in raw["FocusMinutesByDay"]?.objectValue?.pairs ?? [] {
                if let v = p.value.intValue { d[p.key] = v }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .int(Int64($0.value))) }
            raw["FocusMinutesByDay"] = .object(JSONObject(pairs))
        }
    }

    public var lastStudyEnded: Date? {
        get { raw.date("LastStudyEnded") }
        set { raw.setOptionalDate("LastStudyEnded", newValue) }
    }

    /// Latest closing transaction and its reversible task-field patch.
    public var closeCheckpoint: DayCloseCheckpoint? {
        get {
            guard let o = raw["CloseCheckpoint"]?.objectValue else { return nil }
            return DayCloseCheckpoint(json: o)
        }
        set {
            if let newValue {
                raw["CloseCheckpoint"] = .object(newValue.json)
            } else {
                raw["CloseCheckpoint"] = .null
            }
        }
    }

    public var askActualDuration: Bool {
        get { raw.bool("AskActualDuration") ?? false }
        set { raw.setBool("AskActualDuration", newValue) }
    }

    // MARK: Personalization

    public var personalizationEnabled: Bool {
        get { raw.bool("PersonalizationEnabled") ?? true }
        set { raw.setBool("PersonalizationEnabled", newValue) }
    }

    public var showMoveRecommendations: Bool {
        get { raw.bool("ShowMoveRecommendations") ?? false }
        set { raw.setBool("ShowMoveRecommendations", newValue) }
    }

    public var personalizationResetAt: Date? {
        get { raw.date("PersonalizationResetAt") }
        set { raw.setOptionalDate("PersonalizationResetAt", newValue) }
    }

    public var personalizationExcluded: [String] {
        get { raw.strings("PersonalizationExcluded") }
        set { raw.setStrings("PersonalizationExcluded", newValue) }
    }

    // MARK: Academic profile

    public var activeTermId: String? {
        get { raw.str("ActiveTermId") }
        set { raw.setStr("ActiveTermId", newValue) }
    }

    public var academicPeriods: [AcademicPeriod] {
        get { raw.objects("AcademicPeriods").map(AcademicPeriod.init(raw:)) }
        set { raw.setObjects("AcademicPeriods", newValue.map(\.raw)) }
    }

    public var academicEvents: [AcademicEvent] {
        get { raw.objects("AcademicEvents").map(AcademicEvent.init(raw:)) }
        set { raw.setObjects("AcademicEvents", newValue.map(\.raw)) }
    }

    public var examPeriodEnabled: Bool {
        get { raw.bool("ExamPeriodEnabled") ?? false }
        set { raw.setBool("ExamPeriodEnabled", newValue) }
    }

    public var examPeriodStart: Date? {
        get { raw.date("ExamPeriodStart") }
        set { raw.setOptionalDate("ExamPeriodStart", newValue) }
    }

    public var examPeriodEnd: Date? {
        get { raw.date("ExamPeriodEnd") }
        set { raw.setOptionalDate("ExamPeriodEnd", newValue) }
    }

    public var tutorialDone: Bool {
        get { raw.bool("TutorialDone") ?? false }
        set { raw.setBool("TutorialDone", newValue) }
    }

    public var tutorialStep: Int {
        get { raw.int("TutorialStep") ?? 0 }
        set { raw.setInt("TutorialStep", newValue) }
    }

    /// Preferences.GoalsOn: the covering period's goals, otherwise SubjectGoals.
    public func goalsOn(_ day: Date) -> [String: Int] {
        if let period = AcademicProfile.period(self, day) {
            return period.goals
        }
        return subjectGoals
    }

    /// Preferences.SetGoalsOn.
    public mutating func setGoalsOn(_ day: Date, _ goals: [String: Int]) {
        if let period = AcademicProfile.period(self, day) {
            var list = academicPeriods
            if let i = list.firstIndex(where: { $0.id == period.id }) {
                list[i].goals = goals
                academicPeriods = list
            }
        } else {
            subjectGoals = goals
        }
    }

    // MARK: Onboarding, coach, briefing

    public var onboardingDone: Bool {
        get { raw.bool("OnboardingDone") ?? false }
        set { raw.setBool("OnboardingDone", newValue) }
    }

    public var coachEnabled: Bool {
        get { raw.bool("CoachEnabled") ?? true }
        set { raw.setBool("CoachEnabled", newValue) }
    }

    public var autoBriefing: Bool {
        get { raw.bool("AutoBriefing") ?? true }
        set { raw.setBool("AutoBriefing", newValue) }
    }

    public var lastBriefingDay: Date? {
        get { raw.date("LastBriefingDay") }
        set { raw.setOptionalDate("LastBriefingDay", newValue) }
    }

    /// Rest minutes between automatically placed sessions (0–60, default 10).
    public var scheduleRestMinutes: Int {
        get { clamp(raw.int("ScheduleRestMinutes") ?? 10, 0, 60) }
        set { raw.setInt("ScheduleRestMinutes", clamp(newValue, 0, 60)) }
    }

    /// Timetable start, minutes after midnight (0–1439, default 06:00).
    public var timetableStartMinute: Int {
        get { clamp(raw.int("TimetableStartMinute") ?? 360, 0, 1439) }
        set { raw.setInt("TimetableStartMinute", clamp(newValue, 0, 1439)) }
    }

    public var coachRecentMessages: [String] {
        get { raw.strings("CoachRecentMessages") }
        set { raw.setStrings("CoachRecentMessages", newValue) }
    }

    /// 15–180, default 60.
    public var coachIntervalMinutes: Int {
        get { clamp(raw.int("CoachIntervalMinutes") ?? 60, 15, 180) }
        set { raw.setInt("CoachIntervalMinutes", clamp(newValue, 15, 180)) }
    }

    /// Study countdown "start waiting" horizon, 15–1440, default 180.
    public var startWaitMinutes: Int {
        get { clamp(raw.int("StartWaitMinutes") ?? 180, 15, 1440) }
        set { raw.setInt("StartWaitMinutes", clamp(newValue, 15, 1440)) }
    }

    /// alias → canonical subject. An alias equal to its subject registers the subject.
    public var subjectAliases: [String: String] {
        get {
            var d: [String: String] = [:]
            for p in raw["SubjectAliases"]?.objectValue?.pairs ?? [] {
                if let v = p.value.stringValue, !p.key.trimmingCharacters(in: .whitespaces).isEmpty, !v.trimmingCharacters(in: .whitespaces).isEmpty {
                    d[p.key] = v
                }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .string($0.value)) }
            raw["SubjectAliases"] = .object(JSONObject(pairs))
        }
    }

    /// subject → daily goal minutes (outside any academic period).
    public var subjectGoals: [String: Int] {
        get {
            var d: [String: Int] = [:]
            for p in raw["SubjectGoals"]?.objectValue?.pairs ?? [] {
                if let v = p.value.intValue { d[p.key] = v }
            }
            return d
        }
        set {
            let pairs = newValue.sorted { $0.key < $1.key }.map { JSONPair(key: $0.key, value: .int(Int64($0.value))) }
            raw["SubjectGoals"] = .object(JSONObject(pairs))
        }
    }

    /// 1–1440, default 360.
    public var dailyGoalMinutes: Int {
        get { clamp(raw.int("DailyGoalMinutes") ?? 360, 1, 1440) }
        set { raw.setInt("DailyGoalMinutes", clamp(newValue, 1, 1440)) }
    }

    /// 0–1,000,000, default 11000.
    public var hourlyWage: Int {
        get { clamp(raw.int("HourlyWage") ?? 11000, 0, 1_000_000) }
        set { raw.setInt("HourlyWage", clamp(newValue, 0, 1_000_000)) }
    }

    public var focusRecords: [FocusRecord] {
        get { raw.objects("FocusRecords").map(FocusRecord.init(raw:)) }
        set { raw.setObjects("FocusRecords", newValue.map(\.raw)) }
    }

    public var dayResults: [FocusDayResult] {
        get { raw.objects("DayResults").map(FocusDayResult.init(raw:)) }
        set { raw.setObjects("DayResults", newValue.map(\.raw)) }
    }

    /// 1–120, default 25.
    public var focusMinutes: Int {
        get { clamp(raw.int("FocusMinutes") ?? 25, 1, 120) }
        set { raw.setInt("FocusMinutes", clamp(newValue, 1, 120)) }
    }

    /// 1–60, default 5.
    public var breakMinutes: Int {
        get { clamp(raw.int("BreakMinutes") ?? 5, 1, 60) }
        set { raw.setInt("BreakMinutes", clamp(newValue, 1, 60)) }
    }

    /// "manual" | "time" | "system".
    public var themeMode: String {
        get { raw.str("ThemeMode") ?? "manual" }
        set { raw.setStr("ThemeMode", newValue) }
    }

    // MARK: Load (Preferences.Load normalisation)

    /// Applies every repair and clamp of Preferences.Load. Throws for data that
    /// Windows refuses to load (invalid focus records or close checkpoint).
    public static func normalize(_ input: JSONObject) throws -> Preferences {
        var p = Preferences(raw: input)
        var o = p.raw
        let messages = o.strings("CoachRecentMessages").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        o.setStrings("CoachRecentMessages", Array(messages.suffix(20)))
        if o["SubjectGoals"]?.objectValue == nil { o["SubjectGoals"] = .object(JSONObject()) }
        if o["PersonalizationExcluded"]?.arrayValue == nil { o["PersonalizationExcluded"] = .array([]) }
        // Periods and events: drop invalid, repair nested containers.
        var periods = o.objects("AcademicPeriods").map(AcademicPeriod.init(raw:)).filter(\.isValid)
        for i in periods.indices {
            if periods[i].raw["Subjects"]?.arrayValue == nil { periods[i].raw["Subjects"] = .array([]) }
            if periods[i].raw["Goals"]?.objectValue == nil { periods[i].raw["Goals"] = .object(JSONObject()) }
        }
        o.setObjects("AcademicPeriods", periods.map(\.raw))
        let events = o.objects("AcademicEvents").map(AcademicEvent.init(raw:)).filter(\.isValid)
        o.setObjects("AcademicEvents", events.map(\.raw))
        if let active = o.str("ActiveTermId"), !periods.contains(where: { $0.id == active }) {
            o.setStr("ActiveTermId", nil)
        }
        p.raw = o
        p.subjectAliases = p.subjectAliases
        o = p.raw
        o.setInt("CoachIntervalMinutes", clamp(o.int("CoachIntervalMinutes") ?? 60, 15, 180))
        o.setInt("StartWaitMinutes", clamp(o.int("StartWaitMinutes") ?? 180, 15, 1440))
        o.setInt("ScheduleRestMinutes", clamp(o.int("ScheduleRestMinutes") ?? 10, 0, 60))
        o.setInt("TimetableStartMinute", clamp(o.int("TimetableStartMinute") ?? 360, 0, 1439))
        if o["Placements"]?.objectValue == nil { o["Placements"] = .object(JSONObject()) }
        if o["FocusMinutesByDay"]?.objectValue == nil { o["FocusMinutesByDay"] = .object(JSONObject()) }
        // Focus records: an invalid interval aborts loading (original is protected).
        let recordValues = o["FocusRecords"]?.arrayValue ?? []
        var records: [JSONObject] = []
        for v in recordValues {
            guard let r = v.objectValue else {
                throw StoreError.invalid("공부 기록에 잘못된 시간 구간이 있습니다.")
            }
            guard let s = r.date("Start"), let e = r.date("End"), e > s else {
                throw StoreError.invalid("공부 기록에 잘못된 시간 구간이 있습니다.")
            }
            var fixed = r
            if (fixed.str("Id") ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                fixed.setStr("Id", newId())
            }
            records.append(fixed)
        }
        o.setObjects("FocusRecords", records)
        o.setObjects("DayResults", o.objects("DayResults"))
        if let cp = o["CloseCheckpoint"], !cp.isNull {
            guard let obj = cp.objectValue, let checkpoint = DayCloseCheckpoint(json: obj), checkpoint.isValid else {
                throw StoreError.invalid("마감 복구 기록의 형식이 올바르지 않습니다.")
            }
        }
        o.setInt("DailyGoalMinutes", clamp(o.int("DailyGoalMinutes") ?? 360, 1, 1440))
        o.setInt("HourlyWage", clamp(o.int("HourlyWage") ?? 11000, 0, 1_000_000))
        let blocks = o.objects("UnavailableBlocks").filter { UnavailableBlock(raw: $0).isValid }
        o.setObjects("UnavailableBlocks", blocks)
        o.setDouble("TitleSize", clampD(o.double("TitleSize") ?? 14, 12, 24))
        o.setDouble("ClockSize", clampD(o.double("ClockSize") ?? 18, 14, 28))
        o.setDouble("RemainingSize", clampD(o.double("RemainingSize") ?? 13, 11, 24))
        o.setDouble("Opacity", clampD(o.double("Opacity") ?? 1, 0.55, 1))
        o.setDouble("WidgetWidth", clampD(o.double("WidgetWidth") ?? 680, 420, 1600))
        o.setDouble("WidgetHeight", clampD(o.double("WidgetHeight") ?? 210, 110, 900))
        o.setInt("FocusMinutes", clamp(o.int("FocusMinutes") ?? 25, 1, 120))
        o.setInt("BreakMinutes", clamp(o.int("BreakMinutes") ?? 5, 1, 60))
        p.raw = o
        return p
    }

    /// Legacy name used by the store.
    public func validate() throws {
        _ = try Preferences.normalize(raw)
    }
}

# API reference (auto-extracted signatures)

FocusMac views may call anything below. Read the source file for semantics.

## FocusCore/AcademicAssistant.swift
5:public enum AcademicAssistant 
6:    public struct Next: Equatable 
7:        public var task: TaskItem
8:        public var step: TaskStep?
9:        public var remaining: Int
10:        public var available: Int
11:        public var reason: String
12:        public var score: Int
14:        public var title: String 
20:    public static func cutoff(_ task: TaskItem) -> Date 
34:    public static func freeToday(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date) -> Int 
45:    public static func noRecommendation(_ items: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date) -> String 
72:    public static func recommend(_ items: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, examMode: Bool = false) -> Next? 
147:    public struct Part: Equatable 
148:        public var title: String
149:        public var minutes: Int
150:        public var stepId: String?
152:        public init(_ title: String, _ minutes: Int, stepId: String? = nil) 
159:    public struct Placement: Equatable 
160:        public var part: Part
161:        public var start: Date
162:        public var end: Date
165:    public struct ReverseResult: Equatable 
166:        public var slots: [Placement]
167:        public var missing: [String]
171:    public static func reverse(_ target: TaskItem, _ all: [TaskItem], _ blocks: [UnavailableBlock], _ parts: [Part], now: Date, dailyGoal: Int,
232:    public static func lastFit(_ from: Date, _ until: Date, _ minutes: Int, _ reserved: [(Date, Date)]) -> Date? 
255:    public struct Estimate: Equatable 
256:        public var subject: String
257:        public var kind: String
258:        public var records: Int
259:        public var expected: Int
260:        public var actual: Int
262:        public var ratio: Double { Double(actual) / Double(expected) }
264:        public func suggest(_ minutes: Int) -> Int 
271:    public static func learn(_ history: [TaskItem], _ today: Date) -> [Estimate] 
314:    public struct Weekday: Equatable 
316:        public var day: Int
317:        public var done: Int
318:        public var total: Int
322:    public static func patterns(_ history: [TaskItem], _ today: Date) -> [Weekday] 
339:    public struct TimeBand: Equatable 
340:        public var label: String
341:        public var done: Int
342:        public var total: Int
346:    public static func timePatterns(_ history: [TaskItem], _ today: Date) -> [TimeBand] 
368:    public static func typicalDay(_ history: [TaskItem], _ today: Date) -> Int? 
386:public enum StudyAnalytics 
387:    public struct DurationComparison: Equatable 
388:        public var estimated: Int
389:        public var comparableExpected: Int
390:        public var comparableActual: Int
391:        public var enteredSegments: Int
393:        public var difference: Int { comparableActual - comparableExpected }
394:        public var ratio: Double? { comparableExpected > 0 ? Double(comparableActual) / Double(comparableExpected) : nil }
397:    public static func expected(_ goal: DailyStudyGoal) -> Int 
401:    public static func compare(_ goals: [DailyStudyGoal]) -> DurationComparison 
420:    public struct Period: Equatable 
421:        public var minutes: Int
422:        public var previousMinutes: Int
423:        public var days: Int
424:        public var activeDays: Int
425:        public var completed: Int
426:        public var planned: Int
427:        public var moved: Int
428:        public var efficiency: DurationComparison
429:        public var closedAverage: Double?
430:        public var closedDays: Int
431:        public var goalMinutes: Int
432:        public var goalStudyMinutes: Int
433:        public var goalDays: Int
437:    public static func summarize(_ tasks: [TaskItem], _ results: [FocusDayResult], end: Date, days: Int, today: Date, todayGoal: Int) -> Period 
493:public enum SubjectStudyTotals 
495:    public static func aggregate(_ tasks: [TaskItem], from: Date, to: Date, term: AcademicPeriod? = nil) -> [String: Int] 
520:public enum LifeNameRules 
521:    public static func suggest(_ title: String) -> Bool? 
530:public enum LifeClassification 
532:    public static func suggest(_ history: [TaskItem], _ title: String) -> Bool? 

## FocusCore/Availability.swift
6:public enum AvailabilityOccurrences 
7:    public struct Occurrence: Equatable 
8:        public var title: String
9:        public var start: Date
10:        public var end: Date
12:        public init(title: String, start: Date, end: Date) 
19:    public static func between(_ blocks: [UnavailableBlock], _ from: Date, _ until: Date) -> [Occurrence] 
46:    public static func forTimetable(_ blocks: [UnavailableBlock], _ from: Date, _ until: Date) -> [Occurrence] 
83:public enum StudyAvailability 
84:    public struct BlockSlice: Equatable 
85:        public var title: String
87:        public var start: Int
88:        public var end: Int
90:        public init(title: String, start: Int, end: Int) 
97:    public static func clock(_ minute: Int) -> String 
110:    public static func slices(_ blocks: [UnavailableBlock], _ dayIn: Date) -> [BlockSlice] 
121:    public struct BedtimeChange: Equatable 
122:        public var blocks: [UnavailableBlock]
123:        public var details: [String]
127:    public static func delaySleep(_ blocks: [UnavailableBlock], _ now: Date, _ bedtime: Date) -> BedtimeChange 
167:    public static func studySlices(_ blocks: [UnavailableBlock], _ day: Date) -> [BlockSlice] 
178:    public static func studyClock(_ minute: Int) -> String 
184:    public static func availableMinutes(_ blocks: [UnavailableBlock], _ day: Date, _ now: Date) -> Int 
194:    public static func planningAvailableMinutes(_ blocks: [UnavailableBlock], _ dayIn: Date, _ now: Date) -> Int 
204:    public static func calendarAvailableMinutes(_ blocks: [UnavailableBlock], _ day: Date, _ now: Date) -> Int 
224:    public static func dayLabel(_ weekday: Int) -> String 
238:    public static func describe(_ block: UnavailableBlock) -> String 
258:public struct AcademicPeriod: Identifiable, Equatable 
259:    public var raw: JSONObject
261:    public init(raw: JSONObject) 
266:    public init(id: String = newId(), title: String, start: Date, end: Date, vacation: Bool = false, subjects: [String] = [], goals: [String: Int] = [:]) 
279:    public var id: String 
284:    public var title: String 
289:    public var start: Date? 
294:    public var end: Date? 
299:    public var vacation: Bool 
304:    public var subjects: [String] 
309:    public var goals: [String: Int] 
323:    public func covers(_ day: Date) -> Bool 
328:    public var isValid: Bool 
334:public struct AcademicEvent: Identifiable, Equatable 
335:    public var raw: JSONObject
337:    public init(raw: JSONObject) 
342:    public init(id: String = newId(), title: String, start: Date, end: Date, blockStudy: Bool = true, allDay: Bool = true) 
353:    public var id: String 
358:    public var title: String 
363:    public var start: Date? 
368:    public var end: Date? 
373:    public var blockStudy: Bool 
378:    public var allDay: Bool 
383:    public var isValid: Bool 
388:    public func covers(_ day: Date) -> Bool 
394:    public func blocks() -> [UnavailableBlock] 
418:public enum AcademicProfile 
420:    public static func period(_ p: Preferences, _ day: Date) -> AcademicPeriod? 
428:    public static func examMode(_ p: Preferences, _ day: Date) -> Bool 

## FocusCore/BriefingData.swift
5:public enum ScheduleCalendarData 
6:    public struct Entry: Equatable 
7:        public var day: Date
8:        public var label: String
9:        public var title: String
11:        public var color: String
12:        public var details: String
13:        public var task: TaskItem
14:        public var step: TaskStep?
15:        public var isPlan: Bool
16:        public var done: Bool
18:        public var order: Int
22:    public static func entries(_ tasks: [TaskItem], studyDays: Bool = false) -> [Entry] 
88:public enum BriefingData 
89:    public struct Row: Equatable 
90:        public var task: TaskItem
91:        public var step: TaskStep?
92:        public var day: Date
93:        public var title: String
94:        public var caption: String
95:        public var time: String
96:        public var done: Bool
97:        public var moved: Bool
98:        public var order: Int
101:    public struct Day: Equatable 
102:        public var date: Date
103:        public var rows: [Row]
104:        public var load: Int
105:        public var capacity: Int
106:        public var unknown: Int
108:        public var done: Int { rows.filter(\.done).count }
111:    public struct Snapshot: Equatable 
112:        public var today: Day
113:        public var ahead: [Day]
114:        public var deadlines: [TaskItem]
115:        public var planned: Int
116:        public var credited: Int
117:        public var studyDay: Date
118:        public var advice: String
121:    public static func create(_ history: [TaskItem], _ unavailable: [UnavailableBlock], now: Date, goal: Int) -> Snapshot 
242:    public static func loadColor(_ day: Day) -> String 
248:    public static func advice(_ ahead: [Day]) -> String 
284:public enum FocusRecordGroups 
285:    public enum Period: Equatable 
291:    public struct Group: Equatable 
292:        public var subject: String
293:        public var records: [FocusRecord]
294:        public var minutes: Int
297:    public struct Slice: Equatable 
298:        public var record: FocusRecord
299:        public var day: Date
300:        public var start: Date
301:        public var end: Date
304:    public static func bounds(_ records: [FocusRecord], _ now: Date, _ period: Period) -> (start: Date, end: Date) 
319:    public static func name(_ r: FocusRecord) -> String 
324:    public static func summaries(_ records: [FocusRecord], _ start: Date, _ end: Date) -> [Group] 
343:    public static func slices(_ records: [FocusRecord], _ from: Date, _ until: Date) -> [Slice] 

## FocusCore/DayCloseUndo.swift
4:public struct DayCloseStepState: Equatable 
5:    public var id: String
6:    public var progress: Int
7:    public var done: Bool
8:    public var day: Date?
9:    public var start: Int?
10:    public var end: Int?
11:    public var estimate: Int
49:public struct DayCloseTaskState: Equatable 
50:    public var id: String
51:    public var kind: String
52:    public var archived: Bool
53:    public var percent: Int
54:    public var done: Bool
55:    public var completed: Date?
56:    public var plannedDate: Date?
58:    public var start: Date?
59:    public var deadline: Date
60:    public var estimate: Int
61:    public var steps: [DayCloseStepState]
63:    public var goals: [JSONObject]
65:    public var postponements: [JSONObject]
69:    public static func capture(_ task: TaskItem, _ day: Date) -> DayCloseTaskState 
137:    public func same(_ other: DayCloseTaskState) -> Bool 
142:    public func apply(_ task: inout TaskItem, _ day: Date) 
173:public enum DayClosePhase: Int, Equatable 
179:public struct DayClosePatch: Equatable 
180:    public var before: DayCloseTaskState
181:    public var after: DayCloseTaskState
183:    public init(before: DayCloseTaskState, after: DayCloseTaskState) 
190:public struct DayCloseCheckpoint: Equatable 
191:    public var day: Date
192:    public var previousEnded: Date?
193:    public var result: FocusDayResult
194:    public var phase: DayClosePhase
196:    public var reportOnly: Bool
197:    public var patches: [DayClosePatch]
201:    public init(day: Date, previousEnded: Date?, result: FocusDayResult, phase: DayClosePhase, reportOnly: Bool = false, patches: [DayClosePatch]) 
210:    public init?(json o: JSONObject) 
241:    public var json: JSONObject 
258:    public var isValid: Bool 
269:    public static func diff(_ before: [DayCloseTaskState], _ after: [DayCloseTaskState]) -> [DayClosePatch] 
282:    public static func hasUniqueIds(_ tasks: [TaskItem]) -> Bool 
292:    public static func forReportCancellation(_ tasks: [TaskItem], _ result: FocusDayResult, _ previousEnded: Date?) -> DayCloseCheckpoint 
306:    public func matches(_ tasks: [TaskItem], after: Bool) -> Bool 
316:    public func apply(_ tasks: inout [TaskItem], after: Bool) 

## FocusCore/DotNetDate.swift
7:public enum DotNetDate 
8:    public static let defaultString = "0001-01-01T00:00:00"
10:    public static var calendar: Calendar = 
22:    public static func parse(_ text: String) -> Date? 
115:    public static func format(_ date: Date?) -> String 
144:    public static func parseTimeSpan(_ text: String) -> Int? 
170:    public static func formatTimeSpan(_ seconds: Int) -> String 
185:public extension Date 
260:public func minDate(_ a: Date, _ b: Date) -> Date 
264:public func maxDate(_ a: Date, _ b: Date) -> Date 
268:public enum Fmt 
278:    public static let monthDayTime = make("MM.dd HH:mm")
279:    public static let monthDay = make("M월 d일 (E)")
280:    public static let fullDay = make("yyyy년 M월 d일 (E)")
281:    public static let time = make("HH:mm")
282:    public static let yearMonth = make("yyyy년 M월")
283:    public static let shortDay = make("M/d")
284:    public static let weekday = make("E")
285:    public static let stamp = make("yyyyMMdd-HHmmss-SSS")
286:    public static let dayKey = make("yyyy-MM-dd")
288:    public static let md = make("MM.dd")
290:    public static let mdWeekday = make("MM.dd E")
292:    public static let ymd = make("yyyy.MM.dd")
294:    public static let timeSeconds = make("HH:mm:ss")
296:    public static let monthDayTimeSeconds = make("MM.dd HH:mm:ss")
298:    public static let compactDay = make("yyyyMMdd")
300:    public static let compactStamp = make("yyyyMMdd-HHmmss")
302:    public static let widgetDate = make("M월 d일 EEEE")
304:    public static func clock(_ seconds: Int?) -> String 
311:    public static func duration(_ minutes: Int) -> String 

## FocusCore/FocusMetrics.swift
4:public struct FocusDayResult: Equatable 
5:    public var raw: JSONObject
7:    public init(raw: JSONObject) 
11:    public init(day: Date, actual: Int, goal: Int, done: Int, total: Int, moved: Int, score: Int, completionRatio: Double?, scoreVersion: Int) 
31:    public var day: Date 
36:    public var actual: Int 
41:    public var goal: Int 
46:    public var done: Int 
51:    public var total: Int 
56:    public var moved: Int 
61:    public var score: Int 
66:    public var closedAt: Date? 
71:    public var hourlyWageAtClose: Int? 
76:    public var completionRatio: Double? 
81:    public var finalMessage: String? 
86:    public var finalNeutralMessage: String? 
91:    public var finalMessageIsStrong: Bool 
96:    public var scoreVersion: Int 
104:public enum FocusMetrics 
105:    public static func overlap(_ a: Date, _ b: Date, _ c: Date, _ d: Date) -> Double 
112:    public static func adjustLegacyTotal(_ prefs: inout Preferences, _ r: FocusRecord, _ direction: Int) 
126:    public static func actual(_ prefs: Preferences, _ day: Date, live: Date? = nil, now: Date = Date()) -> Int 
137:    public static func unionMinutes(_ intervals: [(Date, Date)], _ a: Date, _ b: Date) -> Double 
141:    public static func recordedMinutes(_ prefs: Preferences, _ live: Date?, _ a: Date, _ b: Date) -> Double 
148:    public static func plannedMinutes(_ tasks: [TaskItem], _ prefs: Preferences, _ a: Date, _ b: Date) -> Double 
198:    public static func calculateScore(_ actual: Int, _ goal: Int, _ completion: Double?) -> Int 
203:    public static func result(_ history: [TaskItem], _ prefs: Preferences, _ day: Date) -> FocusDayResult 
208:    public static func calculateResult(_ tasks: [TaskItem], _ day: Date, _ actual: Int, _ goal: Int, creditBased: Bool = false) -> FocusDayResult 
228:    public static func scoreExplanation(_ version: Int) -> String 
239:    public static func grade(_ score: Int) -> String 
245:    public static func createFinalResult(_ history: [TaskItem], _ prefs: inout Preferences, _ day: Date, now: Date) -> FocusDayResult 
273:    public static func displayMessage(_ result: FocusDayResult, _ prefs: Preferences) -> String 
281:public enum CoachMessages 
308:    public static func level(_ ratio: Double) -> Int 
313:    public static func all(level: Int) -> [String] 
327:    public static func choose(_ ratio: Double, previous: String = "", history: inout [String]) -> String 
337:    public static func choose(_ ratio: Double, previous: String = "") -> String 
364:public enum DurationFeedback 
374:    public static func choose(_ category: Int) -> String 
380:    public static func category(minutes: Int, estimate: Int) -> Int 
387:    public static func suffix(minutes: Int, estimate: Int) -> String 
393:    public static func lines(_ category: Int) -> [String] 

## FocusCore/FocusRecovery.swift
5:public struct PendingFocusSegment: Equatable 
6:    public var id: String
7:    public var start: Date
8:    public var targetEnd: Date
9:    public var observedUntil: Date
10:    public var subject: String
11:    public var title: String
12:    public var taskId: String?
13:    public var stepId: String?
15:    public init(id: String, start: Date, targetEnd: Date, observedUntil: Date, subject: String, title: String, taskId: String?, stepId: String?) 
26:    public var isValid: Bool 
33:    public func observe(_ at: Date) -> PendingFocusSegment 
40:    public var hasStudy: Bool { observedUntil > start }
43:    public static func uncertainGap(_ previous: Date, _ now: Date, _ elapsed: TimeInterval) -> Bool 
75:public enum FocusRecoveryError: Error, LocalizedError 
81:    public var errorDescription: String? 
92:public final class FocusRecoveryJournal 
93:    public let url: URL
95:    public init(url: URL) 
99:    public func read() throws -> PendingFocusSegment? 
108:    public func write(_ checkpoint: PendingFocusSegment) throws 
138:    public func archive(now: Date = Date()) throws -> URL? 
146:    public func clear(_ id: String) throws 

## FocusCore/FocusRisk.swift
5:public struct RiskDemandIndex 
10:    public init(_ work: [PlanEntry], _ active: [TaskItem], _ due: (TaskItem) -> Date) 
52:    public func required(_ due: Date) -> Int 
66:    public func includes(_ key: String, _ due: Date) -> Bool 
73:public enum FocusRisk 
74:    public struct Warning: Equatable 
75:        public var task: TaskItem
77:        public var level: Int
78:        public var message: String
79:        public var required: Int?
80:        public var available: Int?
83:    public static func hasMissingEstimate(_ task: TaskItem) -> Bool 
127:    public static func evaluate(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, dailyGoal: Int = 360, actual: ((Date) -> Int)? = nil) -> [Warning] 
132:    public static func assess(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], _ now: Date, dailyGoal: Int = 360, actual: ((Date) -> Int)? = nil) -> [Warning] 
239:    public static func levelLabel(_ level: Int) -> String 

## FocusCore/FullBackup.swift
8:public final class FullBackup 
9:    public static let names = ["tasks.json", "preferences.json", "theme.txt", "focus-recovery.json"]
12:    public let root: URL
15:    public var folder: URL { root.appendingPathComponent("full-backups", isDirectory: true) }
16:    public var pending: URL { root.appendingPathComponent("restore-pending", isDirectory: true) }
18:    public init(directory: URL) 
23:    public func backups() -> [URL] 
42:    public func create(_ now: Date, _ kind: String) throws -> URL 
65:    public func daily(_ now: Date) throws 
102:    public func stage(_ path: URL, _ now: Date) throws 
116:    public func applyPending() throws 

## FocusCore/Geometry.swift
6:public enum TimetableGeometry 
7:    public struct Segment: Equatable 
8:        public var day: Int
9:        public var start: Double
10:        public var end: Double
11:        public var lane: Int
12:        public var lanes: Int
13:        public var index: Int
16:    public static func displayDay(_ instant: Date, _ boundary: Int) -> Date 
20:    public static func monday(_ date: Date) -> Date 
25:    public static func start(_ monday: Date, _ day: Int, _ boundary: Int) -> Date 
30:    public static func snap(_ minutes: Double, _ step: Int = 5) -> Int 
35:    public static func layout(_ intervals: [(Date, Date)], _ monday: Date, _ boundary: Int) -> [Segment] 
81:    public static func move(_ startIn: Date, _ endIn: Date, dayDelta: Int, minuteDelta: Double, resize: Bool) -> (start: Date, end: Date) 
99:public enum TimetableTextSize 
101:    public static func forTile(width: Double, height: Double, titleLength: Int) -> Double 
118:public enum RecommendationGeometry 
119:    public struct Block: Equatable 
120:        public var start: Date
121:        public var end: Date
122:        public var title: String
124:        public init(start: Date, end: Date, title: String) 
131:    public static func clip(_ block: Block, _ start: Date, _ end: Date) -> Block? 
138:    public static func past(_ day: Date, _ now: Date) -> Block? 
143:    public static func merge(_ blocks: [Block]) -> [Block] 
176:public final class RefreshCadence 
179:    public init() {}
181:    public func due(_ now: Date, minutes: Int = 1) -> Bool 
193:public enum DeadlineCountdown 
195:    public static func format(_ due: Date, _ now: Date) -> String 
214:public enum WidgetLayout 
215:    public static let gap = 3.0
216:    public static let sectionChrome = 6.0
217:    public static let labelWidth = 32.0
218:    public static let overflowWidth = 84.0
220:    public struct Section: Equatable 
222:        public var group: Int
223:        public var start: Int
224:        public var count: Int
225:        public var cardRows: Int
227:        public var columns: Int { group < 0 ? 0 : (count + cardRows - 1) / cardRows }
229:        public func width(_ cellWidth: Double) -> Double 
235:    public struct Band: Equatable 
236:        public var sections: [Section]
238:        public var rows: Int { sections.isEmpty ? 0 : (sections.map(\.cardRows).max() ?? 0) }
239:        public var columns: Int { sections.reduce(0) { $0 + $1.columns } }
240:        public var fixedWidth: Double { sections.reduce(0.0) { $0 + $1.width(0) } + Double(max(0, sections.count - 1)) * WidgetLayout.gap }
241:        public func width(_ cellWidth: Double) -> Double { fixedWidth + Double(columns) * cellWidth }
242:        public func height(_ cellHeight: Double) -> Double 
247:    public struct Layout: Equatable 
248:        public var bands: [Band]
249:        public var cellWidth: Double
250:        public var contentWidth: Double
251:        public var windowWidth: Double
252:        public var total: Int
253:        public var hidden: Int
255:        public var rows: Int { bands.reduce(0) { $0 + $1.rows } }
256:        public var visible: Int { total - hidden }
257:        public func contentHeight(_ cellHeight: Double) -> Double 
354:    public static func chooseAdaptive(_ countsIn: [Int], preferredCell preferredIn: Double, minimumCell minimumIn: Double, cellHeight: Double,

## FocusCore/JSON.swift
6:public enum JSONValue: Equatable 
15:    public var stringValue: String? 
20:    public var intValue: Int? 
29:    public var doubleValue: Double? 
38:    public var boolValue: Bool? 
43:    public var arrayValue: [JSONValue]? 
48:    public var objectValue: JSONObject? 
53:    public var isNull: Bool 
59:public struct JSONPair: Equatable 
60:    public var key: String
61:    public var value: JSONValue
66:public struct JSONObject: Equatable 
69:    public init(_ pairs: [JSONPair] = []) 
81:    public subscript(key: String) -> JSONValue? 
99:    public var keys: [String] 
104:public enum JSONError: Error, LocalizedError 
107:    public var errorDescription: String? 
117:public struct JSONParser 
121:    public static func parse(_ data: Data) throws -> JSONValue 
327:public enum JSONWriter 
329:    public static func data(_ value: JSONValue) -> Data 

## FocusCore/Models.swift
103:public func newId() -> String 
129:public enum TaskKinds 
130:    public static let exam = "시험"
131:    public static let assignment = "과제"
132:    public static let study = "해야 할 일"
133:    public static let project = "프로젝트"
134:    public static let life = "생활"
136:    public static let displayOrder = [study, life, assignment, exam, project]
137:    public static let all = [exam, assignment, study, project]
138:    public static let scheduleOrder = [study, assignment, exam, project]
141:    public static func display(_ kind: String) -> String 
145:    public static func deadlineOnly(_ kind: String) -> Bool 
149:    public static func deadlineLabel(_ kind: String) -> String 
154:    public static func section(_ kind: String, manager: Bool = false) -> String 
170:    public static func color(_ kind: String) -> String 
181:    public static func isOfficial(_ kind: String) -> Bool 
186:public enum TaskPriority 
187:    public static let critical = "매우 중요"
188:    public static let legacyCritical = "존나 중요"
189:    public static let all = [critical, "높음", "보통", "낮음"]
191:    public static func rank(_ p: String?) -> Int 
200:    public static func display(_ p: String?) -> String 
205:    public static func ink(_ p: String?) -> String 
214:    public static func important(_ p: String?) -> Bool 
221:public struct TaskStep: Identifiable, Equatable 
222:    public var raw: JSONObject
224:    public init(raw: JSONObject) 
232:    public init(title: String, estimatedMinutes: Int = 0) 
246:    public var id: String 
251:    public var title: String 
256:    public var done: Bool 
261:    public var scheduleFixed: Bool 
267:    public var progressPercent: Int 
272:    public var plannedDate: Date? 
278:    public var plannedStart: Int? 
283:    public var plannedEnd: Int? 
288:    public var estimatedMinutes: Int 
293:    public var effectiveProgress: Int 
297:    public var effectiveEstimatedMinutes: Int 
303:    public var remainingMinutes: Int 
310:public struct PlanRecoveryEvent: Equatable 
311:    public var raw: JSONObject
313:    public init(raw: JSONObject) 
317:    public init(stepId: String?, recordedAt: Date, fromDay: Date, fromStart: Date?, fromEnd: Date?, toStart: Date, toEnd: Date, progress: Int, reason: String) 
331:    public var stepId: String? { raw.str("StepId") }
332:    public var recordedAt: Date { raw.date("RecordedAt") ?? .distantPast }
333:    public var fromDay: Date { raw.date("FromDay") ?? .distantPast }
334:    public var fromStart: Date? { raw.date("FromStart") }
335:    public var fromEnd: Date? { raw.date("FromEnd") }
336:    public var toStart: Date { raw.date("ToStart") ?? .distantPast }
337:    public var toEnd: Date { raw.date("ToEnd") ?? .distantPast }
338:    public var progress: Int { raw.int("Progress") ?? 0 }
339:    public var reason: String { raw.str("Reason") ?? "" }
345:public struct TaskDisplayState: Equatable 
346:    public var dayText: String
347:    public var phaseText: String
348:    public var remainingText: String
349:    public var batteryLevel: Double
351:    public var batteryColor: String
352:    public var isOverdue: Bool
355:public struct TaskItem: Identifiable, Equatable 
356:    public var raw: JSONObject
358:    public init(raw: JSONObject) 
363:    public static func make(kind: String, title: String, now: Date = Date()) -> TaskItem 
399:    public var id: String 
404:    public var title: String 
409:    public var createdAt: Date? 
414:    public var termId: String? 
419:    public var category: String 
424:    public var priority: String 
429:    public var kindRaw: String? 
435:    public var isLife: Bool 
440:    public var classificationUpdatedAt: Date? 
446:    public var startTime: Date? 
451:    public var deadline: Date 
456:    public var hasDeadline: Bool 
461:    public var isCompleted: Bool 
466:    public var notified: Bool 
471:    public var alertStage: Int 
476:    public var completedAt: Date? 
481:    public var archived: Bool 
486:    public var removedFromSchedule: Bool 
491:    public var scheduleFixed: Bool 
496:    public var subject: String 
501:    public var estimatedMinutes: Int 
507:    public var progressPercent: Int 
512:    public var plannedDate: Date? 
517:    public var dailyGoals: [DailyStudyGoal] 
522:    public var postponements: [PostponementEvent] 
527:    public var recoveryMoves: [PlanRecoveryEvent] 
532:    public var postponementHistoryInitialized: Bool 
537:    public var goalDeadline: Date? 
542:    public var preparationDate: Date? 
547:    public var steps: [TaskStep] 
552:    public var focusSessions: Int 
557:    public var hasDailyGoals: Bool 
561:    public func step(_ id: String?) -> TaskStep? 
568:    public mutating func updateStep(_ id: String, _ change: (inout TaskStep) -> Void) -> Bool 
578:    public var effectiveKind: String 
586:    public var countsAsStudy: Bool 
590:    public var displayKind: String 
595:    public static func remaining(_ minutes: Int, _ percent: Int) -> Int 
600:    public var totalEstimatedMinutes: Int 
608:    public var overallProgress: Int 
623:    public var remainingEstimatedMinutes: Int 
632:    public var stepText: String 
639:    public var goalText: String 
645:    public var officialText: String 
650:    public var scheduleText: String 
660:    public mutating func setCompletionState(_ done: Bool, now: Date) 
671:    public mutating func setCompletion(_ done: Bool, now: Date = Date()) 
675:    public func isToday(_ now: Date) -> Bool 
691:    public func target(_ now: Date) -> Date 
702:    public func isOverdue(_ now: Date) -> Bool 
707:    public var isActive: Bool 
713:    public static func urgencyColorKey(_ days: Double) -> String 
725:    public static func formatSpan(_ seconds: Double) -> String 
738:    public func displayState(_ now: Date, startWaitMinutes: Int = 180, lightPalette: Bool = false) -> TaskDisplayState 
804:public struct FocusRecord: Identifiable, Equatable 
805:    public var raw: JSONObject
807:    public init(raw: JSONObject) 
811:    public init(id: String = newId(), taskId: String?, stepId: String?, start: Date, end: Date, title: String, subject: String, manual: Bool) 
824:    public var id: String 
829:    public var taskId: String? 
834:    public var stepId: String? 
839:    public var start: Date 
844:    public var end: Date 
849:    public var title: String 
854:    public var subject: String 
859:    public var manual: Bool 
865:    public var minutes: Int 
872:public struct UnavailableBlock: Identifiable, Equatable 
873:    public var raw: JSONObject
875:    public var id: String 
879:    public init(raw: JSONObject) 
884:    public init(title: String, days: [Int], startMinute: Int, endMinute: Int) 
897:    public init(title: String, date: Date, through: Date? = nil, startMinute: Int, endMinute: Int) 
903:    public var title: String 
909:    public var date: Date? 
915:    public var throughDate: Date? 
921:    public var days: [Int] 
934:    public var bedtimeOverrides: [String: Date] 
950:    public var startMinute: Int 
955:    public var endMinute: Int 
961:    public var isValid: Bool 
968:    public func matches(_ day: Date) -> Bool 
979:public struct MonitorPlacement: Equatable 
980:    public var raw: JSONObject
982:    public init(raw: JSONObject) 
986:    public init(x: Double, y: Double, width: Double, height: Double, custom: Bool, anchored: Bool) 
997:    public var x: Double { raw.double("X") ?? 0 }
998:    public var y: Double { raw.double("Y") ?? 0 }
999:    public var width: Double { raw.double("Width") ?? 680 }
1000:    public var height: Double { raw.double("Height") ?? 210 }
1001:    public var custom: Bool { raw.bool("Custom") ?? false }
1002:    public var anchored: Bool { raw.bool("Anchored") ?? false }

## FocusCore/Personalization.swift
4:public enum Personalization 
5:    public struct Entry: Equatable 
6:        public var title: String
7:        public var subject: String
8:        public var kind: String
9:        public var termId: String?
10:        public var minutes: Int
11:        public var uses: Int
12:        public var recent: Date
14:        public var key: String { Personalization.entryKey(title, subject, kind) }
17:    public struct Sample: Equatable 
18:        public var taskId: String
19:        public var stepId: String?
20:        public var subject: String
21:        public var kind: String
22:        public var type: String
23:        public var day: Date
24:        public var expected: Int
25:        public var actual: Int
28:    public struct Estimate: Equatable 
29:        public var subject: String
30:        public var kind: String
31:        public var type: String
32:        public var count: Int
33:        public var minutes: Int
34:        public var expected: Int
35:        public var actual: Int
37:        public var key: String { Personalization.estimateKey(subject, kind, type) }
44:    public static func entryKey(_ title: String, _ subject: String, _ kind: String) -> String 
48:    public static func estimateKey(_ subject: String, _ kind: String, _ type: String) -> String 
53:    public static func type(_ title: String) -> String 
63:    public static func entries(_ history: [TaskItem], _ prefs: Preferences) -> [Entry] 
113:    public static func samples(_ history: [TaskItem], from: Date, until: Date) -> [Sample] 
173:    public static func learn(_ history: [TaskItem], _ p: Preferences, _ day: Date) -> [Estimate] 
210:    public static func find(_ estimates: [Estimate], subject: String, kind: String, title: String) -> Estimate? 
220:public enum SubjectRecognition 
221:    public struct Match: Equatable 
222:        public var subject: String?
223:        public var proposed: String?
224:        public var ambiguous: Bool
278:    public static func candidate(_ title: String) -> String? 
300:    public static func recognize(_ title: String, subjects: [String], aliases: [String: String]) -> Match 
346:    public static func names(_ history: [TaskItem], _ prefs: Preferences, today: Date = Date()) -> [String] 

## FocusCore/PostponementLog.swift
5:public struct PostponementEvent: Equatable 
6:    public var raw: JSONObject
8:    public init(raw: JSONObject) 
12:    public init(stepId: String?, title: String, recordedAt: Date, from: Date, to: Date, percent: Int, reason: String = "", imported: Bool = false, manual: Bool? = nil, studyFromDay: Date? = nil, studyRecordedDay: Date
28:    public var stepId: String? { raw.str("StepId") }
29:    public var title: String { raw.str("Title") ?? "" }
30:    public var recordedAt: Date { raw.date("RecordedAt") ?? .distantPast }
31:    public var from: Date { raw.date("From") ?? .distantPast }
32:    public var to: Date { raw.date("To") ?? .distantPast }
33:    public var percent: Int { raw.int("Percent") ?? 0 }
34:    public var reason: String { raw.str("Reason") ?? "" }
35:    public var imported: Bool { raw.bool("Imported") ?? false }
36:    public var manual: Bool? { raw.bool("Manual") }
37:    public var studyFromDay: Date? { raw.date("StudyFromDay") }
38:    public var studyRecordedDay: Date? { raw.date("StudyRecordedDay") }
41:public enum PostponementLog 
43:    public static func initialize(_ task: inout TaskItem) 
61:    public static func record(_ task: inout TaskItem, _ step: TaskStep?, _ fromIn: Date, _ toIn: Date, _ percent: Int, _ now: Date, reason: String = "", manual: Bool = true) -> Bool 
77:    public static func eventDay(_ e: PostponementEvent) -> Date 
82:    public static func isManual(_ e: PostponementEvent) -> Bool 
90:    public static func weekStart(_ day: Date) -> Date 
95:    public static func weeklyManualCount(_ tasks: [TaskItem], _ day: Date) -> Int 
108:    public static func weeklyComment(_ count: Int, _ day: Date) -> String 
124:    public static func count(_ task: TaskItem, _ stepId: String?) -> Int 
128:    public static func total(_ task: TaskItem) -> Int 
132:    public static func rawCount(_ task: TaskItem) -> Int 
137:    public static func badge(_ count: Int) -> String 
141:    public static func rollback(_ task: inout TaskItem, _ count: Int) 

## FocusCore/Preferences.swift
5:public struct Preferences: Equatable 
6:    public var raw: JSONObject
8:    public init(raw: JSONObject = JSONObject()) 
14:    public var opacity: Double 
19:    public var widgetWidth: Double 
24:    public var widgetHeight: Double 
29:    public var customSize: Bool 
35:    public var collapsed: Bool 
40:    public var miniWidget: Bool 
46:    public var todayOnly: Bool 
51:    public var hideFullscreen: Bool 
56:    public var titleSize: Double 
61:    public var clockSize: Double 
66:    public var remainingSize: Double 
71:    public var monitorId: String 
76:    public var placements: [String: MonitorPlacement] 
93:    public var unavailableBlocks: [UnavailableBlock] 
99:    public var effectiveBlocks: [UnavailableBlock] 
104:    public func withEvents(_ blocks: [UnavailableBlock]) -> [UnavailableBlock] 
110:    public mutating func appendBlock(_ block: UnavailableBlock) 
117:    public mutating func removeBlock(atValidIndex index: Int) 
127:    public var alerts: Bool 
132:    public var freeFocusSessions: Int 
138:    public var focusMinutesByDay: [String: Int] 
152:    public var lastStudyEnded: Date? 
158:    public var closeCheckpoint: DayCloseCheckpoint? 
172:    public var askActualDuration: Bool 
179:    public var personalizationEnabled: Bool 
184:    public var showMoveRecommendations: Bool 
189:    public var personalizationResetAt: Date? 
194:    public var personalizationExcluded: [String] 
201:    public var activeTermId: String? 
206:    public var academicPeriods: [AcademicPeriod] 
211:    public var academicEvents: [AcademicEvent] 
216:    public var examPeriodEnabled: Bool 
221:    public var examPeriodStart: Date? 
226:    public var examPeriodEnd: Date? 
231:    public var tutorialDone: Bool 
236:    public var tutorialStep: Int 
242:    public func goalsOn(_ day: Date) -> [String: Int] 
250:    public mutating func setGoalsOn(_ day: Date, _ goals: [String: Int]) 
264:    public var onboardingDone: Bool 
269:    public var coachEnabled: Bool 
274:    public var autoBriefing: Bool 
279:    public var lastBriefingDay: Date? 
285:    public var scheduleRestMinutes: Int 
291:    public var timetableStartMinute: Int 
296:    public var coachRecentMessages: [String] 
302:    public var coachIntervalMinutes: Int 
308:    public var startWaitMinutes: Int 
314:    public var subjectAliases: [String: String] 
331:    public var subjectGoals: [String: Int] 
346:    public var dailyGoalMinutes: Int 
352:    public var hourlyWage: Int 
357:    public var focusRecords: [FocusRecord] 
362:    public var dayResults: [FocusDayResult] 
368:    public var focusMinutes: Int 
374:    public var breakMinutes: Int 
380:    public var themeMode: String 
389:    public static func normalize(_ input: JSONObject) throws -> Preferences 
457:    public func validate() throws 

## FocusCore/RecoveryPlanner.swift
6:public enum RecoverySlots 
7:    public static func overlaps(_ start: Date, _ end: Date, _ otherStart: Date, _ otherEnd: Date) -> Bool 
21:    public static func firstFit(_ from: Date, _ until: Date, _ minutes: Int, _ reserved: [(Date, Date)]) -> Date? 
45:public enum RecoveryPlanner 
46:    public struct Source: Equatable 
47:        public var task: TaskItem
48:        public var step: TaskStep?
49:        public var day: Date
50:        public var start: Int?
51:        public var end: Int?
52:        public var progress: Int
53:        public var estimate: Int
55:        public var cutoff: Date
56:        public var preparation: Date?
57:        public var priority: String
58:        public var fixed: Bool
60:        public var key: String { ScheduleConflicts.key(task.id, step?.id) }
62:        public var title: String 
66:        public var remaining: Int 
70:        public var startAt: Date? 
75:        public var endAt: Date? 
81:        public func sameSource(_ o: Source) -> Bool 
88:    public struct Offer: Equatable 
89:        public var source: Source
90:        public var start: Date
91:        public var end: Date
92:        public var reason: String
94:        public init(source: Source, start: Date, end: Date, reason: String) 
102:    public struct Unplaced: Equatable 
103:        public var title: String
104:        public var reason: String
105:        public var canExtend: Bool
109:    public struct Policy: Equatable 
110:        public var extraWeeks: Int
111:        public var rest: Bool
112:        public var nightUntil: Date?
113:        public var balance: Bool
114:        public var chain: Bool
115:        public var manual: Bool
116:        public var restMinutes: Int
118:        public init(extraWeeks: Int = 1, rest: Bool = false, nightUntil: Date? = nil, balance: Bool = false, chain: Bool = false, manual: Bool = false, restMinutes: Int = 10) 
128:        public var gap: Int { rest ? clamp(restMinutes, 0, 60) : 0 }
131:    public struct Result: Equatable 
132:        public var offers: [Offer]
133:        public var unplaced: [Unplaced]
143:    public static func sources(_ tasks: [TaskItem], includeLife: Bool = false) -> [Source] 
231:    public static func propose(_ items: [TaskItem], _ blocks: [UnavailableBlock], now: Date, weekStart: Date, dailyGoal: Int, actual: @escaping (Date) -> Int,
385:    public static func preview(_ tasks: [TaskItem], _ offers: [Offer]) -> [TaskItem] 
405:    public static func validate(_ offers: [Offer], _ items: [TaskItem], _ blocks: [UnavailableBlock], now: Date, dailyGoal: Int, actual: (Date) -> Int,
458:public enum MovePlanner 
459:    public struct Check: Equatable 
460:        public var available: Bool
461:        public var reason: String
465:    public static func available(_ source: RecoveryPlanner.Source, _ at: Date, _ minutes: Int, now: Date, reservations: [CalendarSlot],
486:    public static func cascade(_ tasks: [TaskItem], _ unavailable: [UnavailableBlock], plannedEnd: Date, actualEnd: Date, now: Date, dailyGoal: Int,

## FocusCore/Schedule.swift
9:public enum UrgencyTone: Equatable 
13:public struct Countdown: Equatable 
14:    public var dayText: String
15:    public var phase: String
16:    public var remainingText: String
17:    public var level: Double
18:    public var tone: UrgencyTone
19:    public var overdue: Bool
22:public enum Display 
23:    public static func format(_ seconds: TimeInterval) -> String 
33:    public static func urgency(days: Double) -> UrgencyTone 
37:    public static func countdown(_ task: TaskItem, now: Date, startWaitMinutes: Int = 180) -> Countdown 
88:    public static func timeBattery(_ task: TaskItem, now: Date) -> (level: Double, tone: UrgencyTone) 
96:    public static func progressBattery(_ percent: Int) -> (level: Double, tone: UrgencyTone) 
105:public struct PlanRow: Identifiable, Equatable 
106:    public var task: TaskItem
107:    public var step: TaskStep?
108:    public var day: Date
110:    public var id: String { task.id + "/" + (step?.id ?? "-") + "/" + Fmt.dayKey.string(from: day) }
112:    public var title: String 
117:    public var isDone: Bool 
122:    public var times: (Int?, Int?) { StudyTime.times(task, step) }
124:    public var timeText: String 
129:    public var startAt: Date? 
135:public enum Schedule 
142:    public static func todayRows(_ tasks: [TaskItem], now: Date) -> [PlanRow] 
177:    public static func tomorrowRows(_ tasks: [TaskItem], now: Date) -> [PlanRow] 
187:    public static func deadlines(_ tasks: [TaskItem], now: Date, includeDone: Bool = false) -> [TaskItem] 
194:    public static func calendarRows(_ tasks: [TaskItem], day: Date, includeDone: Bool) -> [PlanRow] 
225:    public enum IntervalKind: Equatable 
230:    public struct Interval: Identifiable, Equatable 
231:        public var id: String
232:        public var start: Date
233:        public var end: Date
234:        public var title: String
235:        public var kind: IntervalKind
236:        public var taskId: String?
237:        public var stepId: String?
238:        public var done: Bool
242:    public static func intervals(_ tasks: [TaskItem], blocks: [UnavailableBlock], from: Date, until: Date, includeDone: Bool) -> [Interval] 
282:    public static func conflicts(_ tasks: [TaskItem], blocks: [UnavailableBlock], start: Date, end: Date, ignoringTask: String?, ignoringStep: String? = nil) -> [String] 
298:    public enum StatusFilter: String, CaseIterable, Identifiable 
304:        public var id: String { rawValue }
307:    public static func filter(_ tasks: [TaskItem], kind: String?, status: StatusFilter, search: String, now: Date) -> [TaskItem] 
332:    public static func subjects(_ tasks: [TaskItem], aliases: [String: String]) -> [String] 
339:    public static func recognizeSubject(_ title: String, subjects: [String], aliases: [String: String]) -> String? 
349:public enum StudyStats 
351:    public static func focusMinutes(_ records: [FocusRecord], day: Date) -> Int 
356:    public static func completedPlanMinutes(_ tasks: [TaskItem], day: Date) -> Int 
360:    public static func bySubject(_ records: [FocusRecord], from: Date, until: Date) -> [SubjectMinutes] 
369:public struct SubjectMinutes: Identifiable, Equatable 
370:    public var name: String
371:    public var minutes: Int
372:    public var id: String { name }
374:    public init(name: String, minutes: Int) 

## FocusCore/ScheduleConflicts.swift
4:public struct CalendarSlot: Equatable 
5:    public var key: String
6:    public var taskId: String
7:    public var stepId: String?
8:    public var title: String
9:    public var kind: String
10:    public var start: Date
11:    public var end: Date
12:    public var fixed: Bool
13:    public var official: Bool
14:    public var completed: Bool
16:    public init(key: String, taskId: String, stepId: String?, title: String, kind: String, start: Date, end: Date, fixed: Bool, official: Bool = false, completed: Bool = false) 
30:public enum ScheduleConflicts 
31:    public struct Conflict: Equatable 
32:        public var left: CalendarSlot
33:        public var right: CalendarSlot
34:        public var start: Date
35:        public var end: Date
37:        public var key: String 
47:        public var description: String 
52:    public static func key(_ taskId: String, _ stepId: String?) -> String 
56:    public static func fixed(_ task: TaskItem, _ step: TaskStep?) -> Bool 
61:    public static func slots(_ tasks: [TaskItem], includeCompleted: Bool = false, calendarHistory: Bool = false) -> [CalendarSlot] 
105:    public static func find(_ tasks: [TaskItem], _ blocks: [UnavailableBlock], now: Date? = nil, liveEnd: Date? = nil, liveKey: String? = nil) -> [Conflict] 
184:    public static func fixedConflictingTasks(_ slots: [CalendarSlot], _ blocks: [UnavailableBlock]) -> Set<String> 
223:    public static func newConflicts(_ before: [TaskItem], _ after: [TaskItem], _ oldBlocks: [UnavailableBlock], _ newBlocks: [UnavailableBlock], now: Date? = nil, liveEnd: Date? = nil, liveKey: String? = nil) -> [Con
232:public enum ScheduleArchive 
233:    public static func isArchived(_ task: TaskItem) -> Bool 
237:    public static func calendarVisible(_ task: TaskItem) -> Bool 
241:    public static func calendarTasks(_ history: [TaskItem]) -> [TaskItem] 
245:    public static func listTasks(_ history: [TaskItem], archived: Bool) -> [TaskItem] 
253:public enum ScheduleScope 
254:    public static func planMatches(_ plan: StudyPlanRow, _ date: Date?) -> Bool 
263:    public static func widgetMatches(_ task: TaskItem, _ now: Date, todayOnly: Bool) -> Bool 
276:    public static let todayStudyPreviewTarget = 3
279:    public static func tomorrowPreview(_ tasks: [TaskItem], _ now: Date, todayOnly: Bool) -> [StudyPlanRow] 
309:    public static func taskMatches(_ task: TaskItem, _ date: Date?) -> Bool 
320:public enum ScheduleBatch 
321:    public struct Selection: Hashable 
322:        public var taskId: String
323:        public var stepId: String?
325:        public init(taskId: String, stepId: String?) 
331:    public struct Edit: Equatable 
332:        public var target: Selection
333:        public var shiftDays: Int
335:        public var fixed: Bool?
337:        public var priority: String?
339:        public var newStart: Date?
340:        public var newEnd: Date?
342:        public init(target: Selection, shiftDays: Int, fixed: Bool?, priority: String?, newStart: Date? = nil, newEnd: Date? = nil) 
352:    public struct Change: Equatable 
353:        public var edit: Edit
354:        public var before: TaskItem
355:        public var after: TaskItem
356:        public var oldStep: TaskStep?
357:        public var newStep: TaskStep?
359:        public var oldDay: Date { oldStep?.plannedDate ?? WorkloadPlan.defaultDay(before) }
360:        public var newDay: Date { newStep?.plannedDate ?? WorkloadPlan.defaultDay(after) }
362:        public var title: String 
366:        public func describe() -> String 
376:    public struct Preview: Equatable 
377:        public var proposed: [TaskItem]
378:        public var changes: [Change]
381:    public static func eligible(_ tasks: [TaskItem]) -> [Selection] 
399:    public static func signature(_ task: TaskItem) -> String 
408:    public static func tryBuild(_ tasks: [TaskItem], _ edits: [Edit], now: Date, liveTaskId: String?) -> (Preview?, String) 

## FocusCore/Store.swift
3:public enum StoreError: Error, LocalizedError 
6:    public var errorDescription: String? 
15:public final class DataStore 
16:    public let directory: URL
22:    public var tasksFile: URL { directory.appendingPathComponent("tasks.json") }
23:    public var prefsFile: URL { directory.appendingPathComponent("preferences.json") }
24:    public var backupDirectory: URL { directory.appendingPathComponent("backups") }
25:    public var dailyDirectory: URL { directory.appendingPathComponent("backups-daily") }
26:    public var fullBackupDirectory: URL { directory.appendingPathComponent("full-backups") }
27:    public var focusRecoveryFile: URL { directory.appendingPathComponent("focus-recovery.json") }
28:    public var themeFile: URL { directory.appendingPathComponent("theme.txt") }
30:    public static var defaultDirectory: URL 
36:    public init(directory: URL = DataStore.defaultDirectory) 
44:    public static func readTasks(_ data: Data) throws -> [TaskItem] 
80:    public static func encodeTasks(_ tasks: [TaskItem]) -> Data 
85:    public static func readPreferences(_ data: Data) throws -> Preferences 
93:    public func loadTasks() -> ([TaskItem], String?) 
111:    public func loadPreferences() -> (Preferences, String?) 
127:    public func saveTasksResult(_ tasks: [TaskItem]) -> (committed: Bool, message: String?) 
150:    public func saveTasks(_ tasks: [TaskItem]) -> String? 
155:    public func savePreferences(_ prefs: Preferences) -> String? 
168:    public func backups() -> [URL] 
173:    public func dailyBackups() -> [URL] 
205:    public func backupNow() -> String? 
216:    public func restore(_ url: URL) -> ([TaskItem]?, String?) 
237:    public func fullBackup(kind: String = "manual") -> String? 
247:    public func resetAll() -> String? 

## FocusCore/StudyJournal.swift
6:public struct StudyDurationSegment: Equatable 
7:    public var from: Int
8:    public var to: Int
9:    public var minutes: Int
11:    public init(_ from: Int, _ to: Int, _ minutes: Int) 
37:public struct DailyStudyGoal: Equatable 
38:    public var raw: JSONObject
40:    public init(raw: JSONObject) 
45:    public init(day: Date, stepId: String?, title: String, baseline: Int, current: Int, estimatedMinutes: Int) 
68:    public var day: Date 
73:    public var stepId: String? 
78:    public var title: String 
83:    public var baseline: Int 
88:    public var current: Int 
93:    public var estimatedMinutes: Int 
99:    public var plannedStartAt: Date? 
104:    public var moved: Bool 
109:    public var closed: Bool 
114:    public var movedTo: Date? 
119:    public var sliceWholeEstimate: Int? 
124:    public var sliceOffsetMinutes: Int 
129:    public var creditOnly: Bool 
134:    public var creditBaseline: Int? 
139:    public var creditCurrent: Int? 
144:    public var creditEstimate: Int? 
149:    public var creditSubject: String? 
155:    public var actualSegments: [StudyDurationSegment]? 
170:    public var creditMinutes: Int 
174:    public var completion: Double 
181:    public var planned: Double 
188:public enum StudyDuration 
189:    public static func total(_ goal: DailyStudyGoal) -> Int 
203:    public static func trim(_ goal: inout DailyStudyGoal, _ percent: Int) 
217:    public static func record(_ goal: inout DailyStudyGoal, _ previous: Int, _ minutes: Int) 
227:    public static func valid(_ goal: DailyStudyGoal) -> Bool 
245:    public static func correct(_ goal: inout DailyStudyGoal, _ minutes: Int) -> Bool 
256:public enum StudyMath 
258:    public static func unionMinutes(_ intervals: [(Date, Date)], _ a: Date, _ b: Date) -> Double 
277:    public static func calculateScore(_ actual: Int, _ goal: Int, _ completion: Double?) -> Int 
286:public enum StudyJournal 
287:    public static func creditDelta(_ estimate: Int, _ baseline: Int, _ current: Int) -> Int 
295:    public static func credited(_ tasks: [TaskItem], _ day: Date) -> Int 
307:    public static func creditedBySubject(_ tasks: [TaskItem], _ day: Date) -> [String: Int] 
328:    public static func observe(_ tasks: inout [TaskItem], _ now: Date, captureCredit: Bool = false) -> Bool 
470:public struct ProgressChange: Equatable 
471:    public var stepId: String?
472:    public var percent: Int
473:    public var plannedDate: Date
474:    public var timeEdit: StudyTimeEdit?
475:    public var reason: String
477:    public init(stepId: String?, percent: Int, plannedDate: Date, timeEdit: StudyTimeEdit? = nil, reason: String = "") 
487:public struct DailyCloseChange: Equatable 
488:    public var row: StudyPlanRow
489:    public var percent: Int
490:    public var date: Date
491:    public var reason: String
493:    public init(row: StudyPlanRow, percent: Int, date: Date, reason: String = "") 
504:public struct StudyPlanRow: Identifiable, Equatable 
505:    public var task: TaskItem
506:    public var step: TaskStep?
507:    public var day: Date
508:    public var closedGoal: DailyStudyGoal?
510:    public init(task: TaskItem, step: TaskStep?, day: Date, closedGoal: DailyStudyGoal? = nil) 
517:    public var id: String { key }
519:    public var title: String 
525:    public var percent: Int 
531:    public var checked: Bool 
535:    public var postponedCount: Int 
539:    public var minutes: Int 
544:    public var key: String 
549:    public static func steps(_ tasks: [TaskItem], _ today: Date, studyDay: Bool = false) -> [StudyPlanRow] 
594:    public static func due(_ tasks: [TaskItem], _ day: Date) -> [StudyPlanRow] 
599:    public static func dueCalendar(_ tasks: [TaskItem], _ day: Date) -> [StudyPlanRow] 
604:    public static func todayCounts(_ tasks: [TaskItem], _ dayIn: Date) -> (done: Int, total: Int) 
638:    public static func dueForClose(_ tasks: [TaskItem], _ day: Date, now: Date) -> [StudyPlanRow] 
643:    public static func canClose(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date, _ now: Date) -> Bool 

## FocusCore/StudyReview.swift
5:public struct StudyReview 
6:    public struct MovedGroup: Equatable 
7:        public var title: String
9:        public var badge: String
11:        public var lines: [String]
14:    public struct UrgentRow: Equatable 
15:        public var task: TaskItem
17:        public var headline: String
19:        public var detail: String
22:    public var today: Date
23:    public var tomorrow: Date
25:    public var title: String
26:    public let subtitle = "공부일 기준: 오전 6시 ~ 다음 날 오전 6시"
29:    public var result: FocusDayResult?
31:    public var gradeText: String?
33:    public var actualLine: String?
34:    public var explanation: String?
37:    public var mood: String
39:    public var moodWarning: Bool
40:    public var summary: String
41:    public var ratio: Double
43:    public var ratioColor: String?
44:    public var plannedLine: String
45:    public var creditedLine: String
46:    public let footnote = "진척 환산 = 예상시간 × 완료한 비율."
48:    public var goalLines: [(text: String, done: Bool)]
51:    public var movedHeader: String
52:    public var movedCount: Int
53:    public var movedGroups: [MovedGroup]
55:    public var movedEmpty: String?
57:    public var reprimand: String?
60:    public var tomorrowHeading: String
61:    public var tomorrowSummary: String
62:    public var tomorrowOver: Bool
63:    public var tomorrowCapacity: Int
64:    public var tomorrowLoad: Int
66:    public var blockLines: [String]
68:    public var entryLines: [String]
69:    public var tomorrowEmpty: String?
71:    public let urgentHeading = "임박한 시험 · 과제 · 프로젝트"
72:    public var urgent: [UrgentRow]
73:    public var urgentEmpty: String?
75:    public static func build(history: [TaskItem], prefs: Preferences, now: Date) -> StudyReview 

## FocusCore/StudyTime.swift
4:public struct StudyTimeEdit: Equatable 
5:    public var start: Int?
6:    public var end: Int?
7:    public var minutes: Int
9:    public init(start: Int?, end: Int?, minutes: Int) 
17:public struct StudySlice: Equatable 
18:    public var day: Date
19:    public var minutes: Int
20:    public var startAt: Date?
21:    public var endAt: Date?
23:    public init(day: Date, minutes: Int, startAt: Date?, endAt: Date?) 
34:public enum StudyTime 
35:    public static let fullDay = 86400
38:    public static func duration(_ start: Int, _ end: Int) -> Int? 
51:    public static func slotMinutes(_ task: TaskItem, _ step: TaskStep? = nil) -> Int 
57:    public static func effectiveEstimate(_ task: TaskItem, _ step: TaskStep? = nil) -> Int 
62:    public static func repairMissingEstimates(_ task: inout TaskItem) 
77:    public static func slotLabel(_ task: TaskItem, _ step: TaskStep? = nil) -> String 
82:    public static func isOvernight(_ start: Int?, _ end: Int?) -> Bool 
88:    public static func endAt(_ day: Date, _ start: Int, _ end: Int) -> Date 
94:    public static func studyDay(_ actual: Date) -> Date 
98:    public static func dayStart(_ day: Date) -> Date 
102:    public static func startStudyDay(_ day: Date, _ start: Int?, _ end: Int?) -> Date 
109:    public static func reportDay(_ day: Date, _ start: Int?, _ end: Int?) -> Date 
116:    public static func reportDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date) -> Date 
121:    public static func coversDay(_ anchor: Date, _ start: Int?, _ end: Int?, _ day: Date) -> Bool 
126:    public static func coversDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date) -> Bool 
132:    public static func times(_ task: TaskItem, _ step: TaskStep?) -> (Int?, Int?) 
143:    public static func calendarCoversDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ day: Date) -> Bool 
153:    public static func displayDay(_ task: TaskItem, _ step: TaskStep?, _ anchor: Date, _ now: Date) -> Date 
157:    public static func inProgress(_ day: Date, _ start: Int?, _ end: Int?, _ now: Date) -> Bool 
162:    public static func isPast(_ task: TaskItem, _ step: TaskStep?, _ day: Date, _ now: Date) -> Bool 
171:    public static func tryClock(_ input: String, allowSeconds: Bool = false) -> Int? 
184:    public static func parseClock(_ text: String) -> Int? 
189:    public static func tryEdit(start: String, end: String, fallback: Int, optional: Bool) -> StudyTimeEdit? 
198:    public static func clock(_ time: Int?) -> String 
205:    public static func range(_ start: Int?, _ end: Int?) -> String 
210:    public static func endHint(_ edit: StudyTimeEdit) -> String 
216:    public static func allocate(_ day: Date, _ start: Int?, _ end: Int?, _ estimated: Int, _ remaining: Int) -> [StudySlice] 
220:    public static func allocateCalendar(_ day: Date, _ start: Int?, _ end: Int?, _ estimated: Int, _ remaining: Int) -> [StudySlice] 
248:    public static func conflicts(_ blocks: [UnavailableBlock], _ day: Date, _ start: Int?, _ end: Int?) -> Bool 
265:    public static func dday(_ day: Date, _ now: Date) -> String 
270:    public static func ddayColor(_ day: Date, _ now: Date) -> String 
275:    public static func moveStudy(_ task: inout TaskItem, _ day: Date, _ edit: StudyTimeEdit? = nil) 

## FocusCore/TaskUndo.swift
8:public final class TaskUndo 
23:    public init() {}
25:    public static func copy(_ t: TaskItem) -> TaskItem { t }
27:    public static func capture(_ tasks: [TaskItem]) -> [TaskItem] { tasks }
38:    public var count: Int { entries.count }
40:    public func push(before: [TaskItem], after: [TaskItem], day: Date, label: String) 
66:    public func label(_ day: Date) -> String? 
71:    public func clear() 
95:    public func tryUndo(_ tasks: inout [TaskItem], day: Date, focusId: String?, save: ([TaskItem]) -> Bool) -> (ok: Bool, message: String) 

## FocusCore/WidgetGroups.swift
4:public enum DisplayRules 
6:    public static func batteryColorKey(_ levelIn: Double, countdown: Bool) -> String 
14:    public static func fillRect(width: Double, level: Double, fromRight: Bool) -> (x: Double, width: Double) 
20:    public static func riskBadgeColor(critical: Int, tight: Int) -> String 
25:    public static func riskState(_ level: Int) -> String 
29:    public static func riskStateColor(_ level: Int) -> String 
34:    public static func ordered(_ tasks: [TaskItem], _ now: Date) -> [TaskItem] 
49:    public static func ddayColorKey(kind: String, days: Int) -> String 
57:    public static func countdown(_ seconds: Double) -> String 
67:public enum WidgetGroups 
68:    public struct Item: Identifiable, Equatable 
69:        public var task: TaskItem
70:        public var plan: StudyPlanRow?
72:        public var checked: Bool { plan?.checked ?? task.isCompleted }
73:        public var key: String { plan?.key ?? task.id }
74:        public var id: String { key }
75:        public var percent: Int { plan?.percent ?? task.overallProgress }
78:    public struct Group: Identifiable, Equatable 
79:        public var kind: String
81:        public var label: String
82:        public var items: [Item]
83:        public var preview: Bool
85:        public var id: String { label }
89:    public static func items(_ tasks: [TaskItem], _ now: Date, kind: String, todayOnly: Bool) -> [Item] 
113:    public static func build(_ tasks: [TaskItem], _ now: Date, todayOnly: Bool) -> [Group] 
131:    public static func countText(_ groups: [Group], hidden: Int = 0) -> String 
141:    public static func orderKey(_ groups: [Group], _ now: Date) -> String 
152:    public static func dueDay(_ item: Item, _ now: Date) -> Date 

## FocusCore/WorkloadPlan.swift
5:public struct PlanEntry: Equatable 
6:    public var date: Date
7:    public var title: String
8:    public var minutes: Int
9:    public var isLegacy: Bool
10:    public var isUnscheduled: Bool
11:    public var isOvernight: Bool
12:    public var slotStart: Date?
13:    public var slotEnd: Date?
15:    public var parentTask: TaskItem?
16:    public var step: TaskStep?
18:    public init(date: Date, title: String, minutes: Int, isLegacy: Bool = false, isUnscheduled: Bool = false, isOvernight: Bool = false, slotStart: Date? = nil, slotEnd: Date? = nil, parentTask: TaskItem? = nil, step:
32:    public var sourceKey: String? 
38:public enum WorkloadPlan 
39:    public static func defaultDay(_ task: TaskItem) -> Date 
43:    public static func project(_ task: TaskItem, _ step: TaskStep?, _ dayIn: Date, _ percent: Int, edit: StudyTimeEdit? = nil, calendar: Bool = false) -> [PlanEntry] 
69:    public static func remaining(_ tasks: [TaskItem], calendar: Bool = false) -> [PlanEntry] 
89:    public static func minutesOn(_ tasks: [TaskItem], _ day: Date) -> Int 
94:    public static func calendarMinutesOn(_ tasks: [TaskItem], _ day: Date) -> Int 
100:    public static func duration(_ minutesIn: Int) -> String 
106:    public static func loadLevel(_ minutes: Int) -> String 
110:    public struct MoveSuggestion: Equatable 
111:        public var from: Date
112:        public var to: Date
113:        public var title: String
114:        public var minutes: Int
115:        public var sourceBefore: Int
116:        public var sourceAfter: Int
117:        public var destinationBefore: Int
118:        public var destinationAfter: Int
119:        public var task: TaskItem
120:        public var step: TaskStep?
121:        public var isEarly: Bool
125:    public static func cutoff(_ task: TaskItem) -> Date 
219:    public static func suggestions(_ entries: [PlanEntry], weekStart: Date, now: Date, blocks: [UnavailableBlock], tasks tasksIn: [TaskItem]? = nil) -> [MoveSuggestion] 
289:    public static func canApply(_ move: MoveSuggestion, _ tasks: [TaskItem], _ now: Date, _ blocks: [UnavailableBlock]) -> Bool 
307:public enum StudyCapacity 
309:    public static func loadInk(_ prefs: Preferences, _ day: Date, _ load: Int, _ reservations: [CalendarSlot]) -> String 

## FocusMac/AppModel+DayClose.swift
5:extension AppModel 
9:    func finishDayClose(_ checkpointIn: DayCloseCheckpoint, keepClosed: Bool) -> (ok: Bool, message: String) 
10:        var checkpoint = checkpointIn
11:        let previousResults = prefs.dayResults
12:        let previousEnded = prefs.lastStudyEnded
13:        let previousPhase = checkpoint.phase
14:        var p = prefs
17:                var results = p.dayResults.filter { $0.day.startOfDay != checkpoint.day.startOfDay }
31:            var back = prefs
43:    func recoverDayClose() -> (ok: Bool, message: String) 
51:        let before = checkpoint.matches(tasks, after: false)
52:        let after = checkpoint.matches(tasks, after: true)
56:        let keepClosed = checkpoint.phase == .closing ? after : (!before && after)
61:    func retryDayClose() -> ActionResult 
62:        let r = recoverDayClose()
67:    func hasDayCloseCheckpoint(_ day: Date) -> Bool 
73:    func canCancelDayClose(_ day: Date) -> Bool 
80:    func undoDayClose(_ dayIn: Date, options: ActionOptions = ActionOptions()) -> ActionResult 
81:        let day = dayIn.startOfDay
82:        let recovery = recoverDayClose()
87:        let results = prefs.dayResults.filter { $0.day.startOfDay == day }
94:        let result = results[0]
95:        let originalCheckpoint = prefs.closeCheckpoint
96:        let fullRestore = hasDayCloseCheckpoint(day) && originalCheckpoint?.reportOnly == false && (originalCheckpoint?.matches(tasks, after: true) ?? false)
97:        let isToday = day == StudyTime.studyDay(Date())
102:            let text = fullRestore
107:        var checkpoint: DayCloseCheckpoint
112:            var previousEnded: Date?
126:        var working = tasks
128:        let saved = store.saveTasksResult(working)
131:            let restoreError = savePrefsQuietly()
136:        let finish = finishDayClose(checkpoint, keepClosed: false)
140:            var copy = tasks
155:    func closeDayRows() -> [StudyPlanRow] 
156:        let day = todayStudyDay
157:        let rows = StudyPlanRow.dueForClose(activeTasks, day, now: Date())
159:            let ra = TaskPriority.rank(x.element.task.priority)
160:            let rb = TaskPriority.rank(y.element.task.priority)
162:            let ca = WorkloadPlan.cutoff(x.element.task)
163:            let cb = WorkloadPlan.cutoff(y.element.task)
170:    func closeDayContinuingCount() -> Int 
171:        let day = todayStudyDay
172:        let due = StudyPlanRow.due(activeTasks, day).filter { $0.task.countsAsStudy }.count
177:    func closeDayDefaultDate(_ row: StudyPlanRow) -> Date 
178:        let day = todayStudyDay
179:        let slot = StudyTime.times(row.task, row.step)
180:        var next = day.addingDays((slot.0.map { $0 < 6 * 3600 } ?? false) ? 2 : 1)
186:    func closeDay(_ changes: [DailyCloseChange], options: ActionOptions = ActionOptions()) -> ActionResult 
187:        let day = todayStudyDay
198:            let late = changes.contains { c in
200:                let cutoff = WorkloadPlan.cutoff(c.row.task)
212:            let remainingPlans = WorkloadPlan.remaining(activeTasks).filter { e in
215:            var movedPlans: [PlanEntry] = []
219:            var days: [Date] = []
224:                let total = remainingPlans.filter { $0.date == d }.reduce(0) { $0 + $1.minutes } + movedPlans.filter { $0.date == d }.reduce(0) { $0 + $1.minutes }
225:                let capacity = StudyAvailability.availableMinutes(prefs.effectiveBlocks, d, Date())
241:    func performCloseDay(_ day: Date, _ changes: [DailyCloseChange], options: ActionOptions) -> ActionResult 
242:        let now = Date()
244:        let due = StudyPlanRow.dueForClose(activeTasks, day, now: now)
245:        let matchesDue = due.count == changes.count && due.allSatisfy { r in
249:        let recovery = recoverDayClose()
255:        var drafts = activeTasks
263:        var requests: [DurationRequest] = []
270:        let resolved = resolveDurations(requests, options)
274:        var baseline = tasks
276:        let baselineSave = store.saveTasksResult(baseline)
279:        let before = tasks.map { DayCloseTaskState.capture($0, day) }
280:        let previousCheckpoint = prefs.closeCheckpoint
281:        var working = tasks
282:        let stamp = Date()
285:            var t = working[i]
286:            let step = c.row.step.flatMap { t.step($0.id) }
298:                    let previousDeadline = t.deadline
311:            var t = working[i]
312:            var goals = t.dailyGoals
315:                func includeChecked(_ step: TaskStep?, _ stepId: String?, _ title: String, _ planned: Date, _ percent: Int, _ minutes: Int) 
317:                        var g = DailyStudyGoal(day: day.startOfDay, stepId: stepId, title: title, baseline: 100, current: 100, estimatedMinutes: minutes)
322:                let steps = t.steps
332:                let g = goals[gi]
333:                let step = t.step(g.stepId)
334:                let anchor = step?.plannedDate ?? WorkloadPlan.defaultDay(t)
335:                let clock = StudyTime.times(t, step)
336:                let begunSlice = g.sliceWholeEstimate != nil && (clock.0.map { anchor.startOfDay.adding(seconds: $0) <= stamp } ?? false)
350:        let after = working.map { DayCloseTaskState.capture($0, day) }
351:        var p = prefs
352:        let result = FocusMetrics.createFinalResult(working, &p, day, now: stamp)
353:        let checkpoint = DayCloseCheckpoint(day: day, previousEnded: prefs.lastStudyEnded, result: result, phase: .closing, patches: DayCloseCheckpoint.diff(before, after))
360:        let saved = store.saveTasksResult(working)
363:            let restoreError = savePrefsQuietly()
368:        let finish = finishDayClose(checkpoint, keepClosed: true)
380:    func endStudy(options: ActionOptions = ActionOptions()) -> ActionResult 
382:        let recovery = recoverDayClose()
393:        let focusRecovery = recoverPendingFocus()
401:    func studyReview() -> StudyReview 

## FocusMac/AppModel+Focus.swift
6:extension AppModel 
10:    var focusActive: Bool 
16:    var isStudying: Bool { focus?.segmentStart != nil }
19:    var focusLockedTaskId: String? { focusActive ? focus?.taskId : nil }
22:    var focusReservedUntil: Date? { isStudying ? focus?.phaseEnd : nil }
24:    var liveFocusStart: Date? { focus?.segmentStart }
27:    var focusTarget: String { focus?.title ?? "자유 집중" }
30:    var focusButtonText: String 
38:    var focusLabel: String 
46:    var focusCountdown: String 
53:    var focusProgress: Double 
55:        let left: Double
65:    var focusDisplaySeconds: Int 
72:    var runningFocusMinutes: Int 
78:    var todayFocusMinutes: Int 
83:    var todayPlanMinutes: Int 
89:    func uncertainFocusGap(_ now: Date) -> Bool 
101:    func recoverPendingFocus() -> (ok: Bool, message: String) 
115:            let added = addFocusRecord(start: pending.start, end: pending.observedUntil, subject: pending.subject, title: pending.title,
120:            let message = "이전 집중 기록 \(Fmt.monthDayTimeSeconds.string(from: pending.start)) ~ \(Fmt.timeSeconds.string(from: pending.observedUntil))을 복구했습니다. 종료 후의 시간은 포함하
123:            let message = "집중 기록 복구 보류: " + focusErrorText(error) + "\n기존 기록과 복구 파일을 보존했습니다. 시간·기록 충돌을 확인한 뒤 다시 시작하면 복구를 재시
130:    func retryFocusRecovery() 
132:        let r = recoverPendingFocus()
141:    func preserveFocusRecovery() -> ActionResult 
144:            let archived = try focusJournal.archive()
154:    func saveRecoveredFocus() 
159:    func discardRecoveredFocus() 
171:        let recovery = recoverPendingFocus()
177:        let checkpoint = PendingFocusSegment(id: newId(), start: start, targetEnd: start.addingTimeInterval(remaining), observedUntil: start,
188:        var next = f
199:        let next = previous.observe(at)
221:        var end = endIn
229:        let finalSegment = checkpoint.observe(end)
231:            let added = addFocusRecord(start: finalSegment.start, end: finalSegment.observedUntil, subject: finalSegment.subject, title: finalSegment.title,
253:    func startFocus(taskId: String?, stepId: String? = nil) -> ActionResult 
254:        let task = self.task(taskId)
263:            var valid = false
276:        let minutes = prefs.focusMinutes
277:        let previous = focus
288:    func startFocus(row: PlanRow?, pomodoro: Bool) 
292:    func pauseFocus() 
294:        let current = Date()
306:    func resumeFocus() 
314:    func stopFocus() 
315:        let current = Date()
316:        var observedEnd = current
332:    func tickFocus(_ current: Date) 
334:            var validEnd = last < target ? last : target
349:                    let saved = store.saveTasksResult(tasks)
375:    func addFocusRecord(start: Date, end: Date, subject: String, title: String, manual: Bool, taskId: String? = nil, stepId: String? = nil, recordId: String? = nil) -> (ok: Bool, message: String) 
379:        let records = prefs.focusRecords
380:        let liveOverlap = manual && (focus?.segmentStart.map { $0 < end } ?? false)
384:        let record = FocusRecord(id: recordId ?? newId(), taskId: taskId, stepId: stepId, start: start, end: end,
386:        let previous = prefs
387:        var p = prefs
399:    func editFocusRecord(_ id: String, start: Date, end: Date, subject: String, title: String) -> ActionResult 
400:        var records = prefs.focusRecords
404:        let overlaps = records.enumerated().contains { $0.offset != i && $0.element.start < end && $0.element.end > start }
408:        let previous = prefs
409:        var p = prefs
426:    func deleteFocusRecord(_ id: String) 
435:        var records = prefs.focusRecords
437:        let previous = prefs
438:        var p = prefs
439:        let record = records.remove(at: i)
450:    func addManualRecord(title: String, subject: String, start: Date, minutes: Int) 
451:        let r = addFocusRecord(start: start, end: start.addingMinutes(minutes), subject: subject, title: title, manual: true)
455:    func deleteRecord(_ id: String) 
462:    var coachMessage: String 
466:    func refreshCoachIfEmpty() 
472:            let result = FocusMetrics.result(tasks, prefs, StudyTime.studyDay(Date()))
476:                var recent = prefs.coachRecentMessages
485:    func coachModeChanged() 
486:        let current = Date()
497:    func tickCoach(_ current: Date) 
502:        let day = StudyTime.studyDay(current)
503:        let credited = StudyJournal.credited(tasks, day)
504:        let expected = tasks.flatMap { $0.dailyGoals }.filter { $0.day.startOfDay == day }.reduce(0) { $0 + StudyAnalytics.expected($1) }
505:        let minute = current.timeOfDayMinutes
506:        let inBlock = StudyAvailability.slices(prefs.effectiveBlocks, current.startOfDay).contains { Double($0.start) <= minute && Double($0.end) > minute }
507:        let ended = prefs.lastStudyEnded.map { StudyTime.studyDay($0) == day } ?? false
508:        let protectedTime = (focus?.onBreak ?? false) || (focus?.isPaused ?? false) || ended || inBlock
509:        let interval = Double(prefs.coachIntervalMinutes)
524:        let gained = max(0, credited - coachCredit)
525:        let workGained = max(0, expected - coachExpected)
528:        let planned = FocusMetrics.plannedMinutes(activeTasks, prefs, windowStart, current)
530:        let timerMinutes = FocusMetrics.recordedMinutes(prefs, liveFocusStart, windowStart, current)
531:        let evidence = max(Double(workGained), timerMinutes)
532:        var feedback: String
536:            var recent = prefs.coachRecentMessages

## FocusMac/AppModel+Planning.swift
5:struct ReplanPreview 
6:    var block: UnavailableBlock
7:    var blocks: [UnavailableBlock]
8:    var from: Date
9:    var until: Date
10:    var impacted: [CalendarSlot]
11:    var result: RecoveryPlanner.Result
12:    var policy: RecoveryPlanner.Policy
13:    var unresolved: [CalendarSlot]
14:    var oldBlocks: [UnavailableBlock]
17:    var header: String 
22:    var moveLines: [(title: String, change: String)] 
24:            let a = o.source.startAt.map { Fmt.monthDayTime.string(from: $0) } ?? ""
25:            let b = o.source.endAt.map { Fmt.time.string(from: $0) } ?? ""
31:    var unresolvedLines: [String] 
37:    var emptyLine: String? { impacted.isEmpty ? "겹치는 시간 지정 공부 계획이 없습니다." : nil }
39:    static let note = "시간 미정 계획은 자동 이동하지 않습니다. 적용하면 공부 불가 시간과 이동 계획을 따로 저장합니다. 실행 취소는 공부 계획에만 적용됩니다."
42:extension AppModel 
44:    func creditedLookup() -> (Date) -> Int 
45:        let history = tasks
52:    func checkAlerts(_ current: Date) -> Bool 
54:        var messages: [String] = []
55:        var dirty = false
56:        var working = tasks
58:            let t = working[i]
59:            let left = t.deadline.timeIntervalSince(current) / 60
60:            let stage = left <= 0 ? 3 : left <= 10 ? 2 : left <= 60 ? 1 : 0
72:        var text = messages.prefix(5).joined(separator: "\n")
80:    func dailyBackup(_ current: Date) 
81:        let day = current.startOfDay
93:    func backups() -> [URL] 
98:    func backupNow() -> String? 
101:        let saved = store.saveTasksResult(tasks)
113:    func restoreBackup(_ url: URL) -> String? 
116:        let full = FullBackup(directory: store.directory)
125:        let outcome = store.restore(url)
135:    func restore(_ url: URL) 
145:    func maybeBriefing(_ current: Date) 
146:        let day = StudyTime.studyDay(current)
147:        let hour = DotNetDate.calendar.component(.hour, from: current)
150:        let minute = current.timeOfDayMinutes
152:        let active = activeTasks
154:        let blocks = prefs.effectiveBlocks
155:        let next = AcademicAssistant.recommend(active, blocks, current, examMode: AcademicProfile.examMode(prefs, current))
156:        let risk = FocusRisk.evaluate(active, blocks, current, dailyGoal: prefs.dailyGoalMinutes, actual: creditedLookup()).first { $0.level >= 2 }
157:        var message = "오늘의 브리핑\n"
177:    func riskAssessment() -> [FocusRisk.Warning] 
182:    var riskWarnings: [FocusRisk.Warning] 
187:    var riskBadgeCount: Int 
192:    func briefing() -> BriefingData.Snapshot 
197:    func recommendation() -> AcademicAssistant.Next? 
198:        let current = Date()
202:    func noRecommendationText() -> String 
207:    func widgetGroups() -> [WidgetGroups.Group] 
212:    func todayCounts() -> (done: Int, total: Int) 
217:    func toggleScope() 
224:    func buildScheduleBatch(_ edits: [ScheduleBatch.Edit]) -> (preview: ScheduleBatch.Preview?, message: String) 
225:        let r = ScheduleBatch.tryBuild(activeTasks, edits, now: Date(), liveTaskId: focusLockedTaskId)
230:    func batchSignatures(_ preview: ScheduleBatch.Preview) -> [String: String] 
231:        var result: [String: String] = [:]
239:    func applyScheduleBatch(_ edits: [ScheduleBatch.Edit], expected: [String: String], options: ActionOptions = ActionOptions()) -> ActionResult 
241:        func matches() -> Bool 
246:        let built = buildScheduleBatch(edits)
250:        let current = Date()
251:        let r = commitTasks(label: "일정 일괄 편집") { list in
254:                var t = list[i]
255:                let step = c.oldStep.flatMap { t.step($0.id) }
281:    func moveSlot(taskId: String, stepId: String?, start: Date, end: Date, options: ActionOptions = ActionOptions()) -> ActionResult 
282:        let edits = [ScheduleBatch.Edit(target: ScheduleBatch.Selection(taskId: taskId, stepId: stepId), shiftDays: 0, fixed: nil, priority: nil, newStart: start, newEnd: end)]
283:        let built = buildScheduleBatch(edits)
289:    func move(taskId: String, stepId: String?, byMinutes delta: Int) 
292:        let next = TimetableGeometry.move(slot.start, slot.end, dayDelta: 0, minuteDelta: Double(delta), resize: false)
297:    func resize(taskId: String, stepId: String?, byMinutes delta: Int) 
300:        let next = TimetableGeometry.move(slot.start, slot.end, dayDelta: 0, minuteDelta: Double(delta), resize: true)
306:    func buildRecoveryPlan(weekStart: Date, policy: RecoveryPlanner.Policy? = nil, onlyKeys: Set<String>? = nil) -> RecoveryPlanner.Result 
312:    func applyRecoveryPlan(_ offers: [RecoveryPlanner.Offer], policy: RecoveryPlanner.Policy? = nil, blocks: [UnavailableBlock]? = nil) -> ActionResult 
313:        let current = Date()
315:        let effective = blocks.map { prefs.withEvents($0) } ?? prefs.effectiveBlocks
321:        let manual = policy?.manual == true
322:        let r = commitTasks(label: "일정 자동 배치") { list in
324:                let source = offer.source
326:                var t = list[i]
327:                let step = source.step.flatMap { t.step($0.id) }
330:                var moves = t.recoveryMoves
356:    func weekLoadSuggestions(weekStart: Date) -> [WorkloadPlan.MoveSuggestion] 
357:        let active = activeTasks
362:    func applyStudyMove(_ move: WorkloadPlan.MoveSuggestion) -> ActionResult 
363:        let current = Date()
368:        let r = commitTasks(label: "일정 이동") { list in
370:            var t = list[i]
371:            let step = move.step.flatMap { t.step($0.id) }
388:    func canGenerateAutoPlan(_ taskId: String) -> Bool 
395:    func autoPlanDefaults(_ taskId: String) -> (scope: String, total: Int, existing: Bool) 
397:        let steps = t.steps
401:        let scope: String
413:    func autoPlanParts(_ taskId: String, scope: String, total: String) -> (parts: [AcademicAssistant.Part]?, error: String) 
415:        var parts: [AcademicAssistant.Part]
419:            let names = scope.components(separatedBy: CharacterSet.newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
434:    func reversePreview(_ taskId: String, parts: [AcademicAssistant.Part], dayBefore: Bool, rest: Bool) -> AcademicAssistant.ReverseResult? 
441:    func reverseSteps(_ taskId: String, _ result: AcademicAssistant.ReverseResult) -> [TaskStep] 
442:        let existing = task(taskId)?.steps ?? []
444:            var step: TaskStep
458:    func applyReversePlan(_ taskId: String, parts: [AcademicAssistant.Part], dayBefore: Bool, rest: Bool,
461:              let again = reversePreview(taskId, parts: parts, dayBefore: dayBefore, rest: rest), again.slots == previewed.slots else 
464:        let existing = !t.steps.isEmpty
465:        var draft = t
472:        var next = original
475:            let today = StudyTime.studyDay(Date())
476:            var goals = next.dailyGoals
482:        let r = commitTaskDetails(next, isNew: false, previous: original)
488:    func replanPreview(title: String, day: Date, start: String, end: String, rest: Bool) -> (preview: ReplanPreview?, message: String) 
490:        let current = Date()
491:        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
493:              let a = StudyTime.tryClock(start), let b = StudyTime.tryClock(end), a != b, !name.isEmpty else 
496:        let from = day.startOfDay.adding(seconds: a)
497:        let until = StudyTime.endAt(day, a, b)
502:        let block = UnavailableBlock(title: name, date: day, startMinute: a / 60, endMinute: b / 60)
503:        let oldBlocks = prefs.unavailableBlocks
504:        let blocks = oldBlocks + [block]
505:        let impacted = ScheduleConflicts.slots(activeTasks).filter { RecoverySlots.overlaps(from, until, $0.start, $0.end) }
506:        let keys = Set(impacted.filter { !$0.official }.map(\.key))
507:        let week = PostponementLog.weekStart(current)
508:        let weeks = max(1, week.daysUntil(day.startOfDay) / 7 + 1)
509:        let policy = RecoveryPlanner.Policy(extraWeeks: weeks, rest: rest, restMinutes: prefs.scheduleRestMinutes)
510:        let result = RecoveryPlanner.propose(activeTasks, prefs.withEvents(blocks), now: current, weekStart: week, dailyGoal: prefs.dailyGoalMinutes,
512:        let moved = Set(result.offers.map { $0.source.key })
513:        let unresolved = impacted.filter { !moved.contains($0.key) }
518:    func applyReplan(_ preview: ReplanPreview, options: ActionOptions = ActionOptions()) -> ActionResult 
519:        let current = Date()
520:        let impactedNow = ScheduleConflicts.slots(activeTasks).filter { RecoverySlots.overlaps(preview.from, preview.until, $0.start, $0.end) }
521:        let liveClash = focusReservedUntil.map { RecoverySlots.overlaps(preview.from, preview.until, current, $0) } ?? false
526:           let error = RecoveryPlanner.validate(preview.result.offers, activeTasks, prefs.withEvents(preview.blocks), now: current, dailyGoal: prefs.dailyGoalMinutes,
534:        let previous = prefs.unavailableBlocks
541:            let applied = applyRecoveryPlan(preview.result.offers, policy: preview.policy)
553:    func moveSource(taskId: String, stepId: String?) -> RecoveryPlanner.Source? 
560:    func moveCheck(_ source: RecoveryPlanner.Source, at: Date, minutes: Int, rest: Bool) -> MovePlanner.Check 
561:        let current = Date()
562:        let reservations = ScheduleConflicts.slots(tasks, includeCompleted: true, calendarHistory: true).filter { !$0.completed || $0.end > current }
563:        let unavailable = AvailabilityOccurrences.between(prefs.effectiveBlocks, at.startOfDay.addingDays(-1), at.startOfDay.addingDays(2))
571:    static func makeUnavailableBlock(title: String, mode: String, days: [Int], date: Date?, start: String, end: String, allDay: Bool) -> (block: UnavailableBlock?, error: String) 
572:        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
574:        var startMinute = 0
575:        var endMinute = 1440
577:            let endText = end.trimmingCharacters(in: .whitespaces)
579:            let endValue: Int?
593:        let list = mode == "매일 반복" ? Array(0...6) : days
599:    func saveUnavailableBlocks(_ blocks: [UnavailableBlock], options: ActionOptions = ActionOptions()) -> ActionResult 
603:        let previous = prefs.unavailableBlocks
613:    func delaySleep(until bedtime: Date) -> StudyAvailability.BedtimeChange 
619:    func saveAcademicPeriods(_ periods: [AcademicPeriod], activeTermId: String?) -> String? 
620:        let previous = prefs
630:    func saveAcademicEvents(_ events: [AcademicEvent], options: ActionOptions = ActionOptions()) -> ActionResult 
631:        var preview = prefs
633:        let newBlocks = preview.effectiveBlocks
634:        let liveKey = focus?.taskId.map { ScheduleConflicts.key($0, focus?.stepId) }
635:        let conflicts = ScheduleConflicts.newConflicts(activeTasks, activeTasks, prefs.effectiveBlocks, newBlocks, now: Date(), liveEnd: focusReservedUntil, liveKey: liveKey)
639:        let previous = prefs
648:    func setExamPeriod(enabled: Bool, start: Date?, end: Date?) -> String? 
655:    var currentPeriod: AcademicPeriod? { AcademicProfile.period(prefs, Date()) }
657:    var examMode: Bool { AcademicProfile.examMode(prefs, Date()) }
662:    var subjects: [String] 
666:    func subjectGoals(on day: Date = Date()) -> [String: Int] 
671:    func setSubjectGoals(_ goals: [String: Int], on day: Date = Date()) -> String? 
673:        let previous = prefs
683:    func setAlias(alias aliasIn: String, subject subjectIn: String, options: ActionOptions = ActionOptions()) -> ActionResult 
684:        let subject = subjectIn.trimmingCharacters(in: .whitespacesAndNewlines)
686:        let aliasText = aliasIn.trimmingCharacters(in: .whitespacesAndNewlines)
687:        let alias = aliasText.isEmpty ? subject : aliasText
688:        var aliases = prefs.subjectAliases
693:        let previous = prefs.subjectAliases
702:    func removeAlias(_ alias: String) 
703:        var aliases = prefs.subjectAliases
710:    func subjectTotals(from: Date, to: Date, term: AcademicPeriod? = nil) -> [String: Int] 
714:    func recognizeSubject(_ title: String) -> SubjectRecognition.Match 
720:    func personalizationEntries() -> [Personalization.Entry] 
724:    func personalizationEstimates() -> [Personalization.Estimate] 
728:    func excludePersonalization(_ key: String) 
729:        var list = prefs.personalizationExcluded
736:    func clearPersonalizationExclusions() 
742:    func resetPersonalization() 
748:    func lifeSuggestion(_ title: String) -> Bool? 

## FocusMac/AppModel+Tasks.swift
6:extension AppModel 
10:    func durationRequest(_ task: TaskItem, _ step: TaskStep?, next: Int, previousOverride: Int? = nil, estimateOverride: Int? = nil) -> DurationRequest? 
12:        let previous = previousOverride ?? step?.effectiveProgress ?? (task.effectiveKind == TaskKinds.study ? task.overallProgress : task.progressPercent)
13:        let day = todayStudyDay
14:        let goals = task.dailyGoals
15:        let goal = goals.first { $0.day.startOfDay == day && $0.stepId == step?.id }
16:        let prior = goals.filter { $0.day.startOfDay < day && $0.stepId == step?.id }.map { $0.creditCurrent ?? $0.current }.max() ?? 0
17:        let baseline = max(previous, goal?.creditBaseline ?? prior)
19:        let estimateBase = goal?.creditEstimate ?? estimateOverride ?? step?.effectiveEstimatedMinutes ?? StudyTime.effectiveEstimate(task)
20:        let estimate = StudyJournal.creditDelta(estimateBase, baseline, next)
21:        let title = step == nil ? task.title : task.title + " · " + (step?.title ?? "")
26:    func resolveDurations(_ requests: [DurationRequest], _ options: ActionOptions) -> (requests: [DurationRequest]?, prompt: ActionResult?) 
31:            let questions = requests.map { DurationQuestion(id: $0.key, title: $0.title, estimate: $0.estimate) }
34:        var filled = requests
43:    static func recordDurations(_ requests: [DurationRequest], in tasks: inout [TaskItem], now: Date) 
44:        let day = StudyTime.studyDay(now)
47:            var goals = tasks[ti].dailyGoals
55:    func captureToday() 
56:        var copy = tasks
64:    func scheduleWarnings(_ proposed: [TaskItem], blocks: [UnavailableBlock]? = nil) -> [ScheduleConflicts.Conflict] 
65:        let liveKey = focus?.taskId.map { ScheduleConflicts.key($0, focus?.stepId) }
66:        let newBlocks = blocks.map { prefs.withEvents($0) } ?? prefs.effectiveBlocks
71:    func confirmScheduleWarnings(_ proposed: [TaskItem], blocks: [UnavailableBlock]? = nil, options: ActionOptions, cancelMessage: String) -> ActionResult? 
72:        let conflicts = scheduleWarnings(proposed, blocks: blocks)
74:        let request = ConfirmationRequest(kind: .conflicts, title: "일정 시간이 겹칩니다", message: "겹치는 시간 \(conflicts.count)건",
80:        var start: Date?
81:        var deadline: Date
82:        var day: Date?
83:        var stepStart: Int?
84:        var stepEnd: Int?
88:        let step = task.step(focus?.stepId)
93:    func confirmDraft(_ draft: TaskItem, isNew: Bool, options: ActionOptions, cancelMessage: String = "일정 변경을 취소했습니다.") -> ActionResult? 
94:        let original = activeTasks.first { $0.id == draft.id }
96:            let changed = focusSlot(original) != focusSlot(draft) || (focus?.stepId != nil && draft.step(focus?.stepId) == nil)
100:            let oldSlots = ScheduleConflicts.slots([original], includeCompleted: true).filter { $0.fixed && !$0.official && !$0.completed }
101:            var newSlots: [String: CalendarSlot] = [:]
105:            let moved = oldSlots.filter { s in
113:        let proposed = activeTasks.filter { $0.id != draft.id } + [draft]
120:    func commitTaskDetails(_ taskIn: TaskItem, isNew: Bool, previous: TaskItem?, durations: [DurationRequest]? = nil) -> (ok: Bool, message: String) 
121:        var task = taskIn
122:        let now = Date()
123:        var undoBefore = tasks
138:        var working = tasks
146:            var single = [working[i]]
153:                let existedBefore = previous?.steps.contains { $0.id == request.stepId } ?? false
155:                var goals = working[ti].dailyGoals
166:        let result = store.saveTasksResult(working)
177:    func addTask(_ draft: TaskItem, options: ActionOptions = ActionOptions()) -> ActionResult 
181:        let r = commitTaskDetails(draft, isNew: true, previous: nil)
187:    func saveTaskDetails(_ draft: TaskItem, isNew: Bool, options: ActionOptions = ActionOptions()) -> ActionResult 
191:        let stored = isNew ? nil : task(draft.id)
192:        var requests: [DurationRequest] = []
193:        let original = stored ?? draft
195:            let originalStep = stored?.step(edited.id)
196:            let prior = originalStep?.effectiveProgress ?? 0
201:               let request = durationRequest(original, originalStep ?? edited, next: edited.effectiveProgress, previousOverride: prior, estimateOverride: originalStep?.effectiveEstimatedMinutes ?? edited.effectiveEst
205:        let resolved = resolveDurations(requests, options)
207:        let durations = resolved.requests ?? []
208:        let studyOnly = draft.effectiveKind == TaskKinds.study
210:            let r = commitTaskDetails(draft, isNew: true, previous: nil, durations: durations)
216:        var t = previous
217:        let now = Date()
218:        let originalDay = WorkloadPlan.defaultDay(t)
219:        let previousSteps = t.steps
241:        let keep = Set(draft.steps.map(\.id))
242:        var goals = t.dailyGoals
243:        let today = StudyTime.studyDay(now)
252:        let r = commitTaskDetails(t, isNew: false, previous: previous, durations: durations)
258:    func deleteTask(_ id: String) -> ActionResult 
260:        let today = todayStudyDay
261:        let r = commitTasks(label: "일정 삭제") { list in
265:            var goals = list[i].dailyGoals
276:    func restoreArchived(_ id: String) -> ActionResult 
278:        let r = commitTasks(label: "보관 항목 복원") { list in
286:    func clearCompleted() -> ActionResult 
287:        let locked = focusLockedTaskId
288:        let ids = activeTasks.filter { $0.isCompleted && $0.id != locked }.map(\.id)
290:        let set = Set(ids)
291:        let r = commitTasks(label: "완료항목 정리") { list in
300:    func correctStudyDuration(taskId: String, stepId: String?, day: Date, minutes: Int) -> ActionResult 
307:        var goals = t.dailyGoals
314:        let r = commitTasks(label: "공부시간 수정") { list in
324:    func setCompleted(_ taskId: String, _ done: Bool, resetPreparation: Bool = false, options: ActionOptions = ActionOptions()) -> ActionResult 
327:        let current = task.isCompleted || (task.effectiveKind == TaskKinds.study && task.overallProgress >= 100)
330:            var draft = task
336:        var requests: [DurationRequest] = []
338:           let request = durationRequest(task, nil, next: 100) 
341:        let resolved = resolveDurations(requests, options)
344:        let now = Date()
345:        let r = commitTasks(label: "완료 변경") { list in
358:    func setParentPlanCompleted(_ taskId: String, _ done: Bool, day: Date, options: ActionOptions = ActionOptions()) -> ActionResult 
366:    func setStepCompleted(_ taskId: String, _ stepId: String, _ done: Bool, options: ActionOptions = ActionOptions()) -> ActionResult 
373:            var draft = task
382:        var requests: [DurationRequest] = []
386:        let resolved = resolveDurations(requests, options)
389:        let now = Date()
390:        let r = commitTasks(label: "세부계획 완료 변경") { list in
410:    static func projectProgress(_ task: inout TaskItem, _ stepId: String?, _ percent: Int, _ date: Date, _ time: StudyTimeEdit?) 
430:    func applyProgressDialog(_ taskId: String, _ changesIn: [ProgressChange], options: ActionOptions = ActionOptions()) -> ActionResult 
432:        let today = Date().startOfDay
433:        var changes: [ProgressChange] = []
434:        var originals: [Date] = []
439:            let step = task.step(c.stepId)
440:            let original = (step?.plannedDate ?? WorkloadPlan.defaultDay(task)).startOfDay
442:            let date = c.plannedDate.startOfDay
444:                let afterCutoff = task.effectiveKind != TaskKinds.study && date > WorkloadPlan.cutoff(task).startOfDay
445:                let beforePrep = task.preparationDate.map { date < $0.startOfDay } ?? false
453:        let others = WorkloadPlan.remaining(activeTasks).filter { e in
458:        let now = Date()
459:        var projected: [PlanEntry] = []
460:        var changedDays: [Date] = []
462:            let entries = WorkloadPlan.project(task, task.step(c.stepId), c.plannedDate, c.percent, edit: c.timeEdit)
472:                let total = others.filter { $0.date == day }.reduce(0) { $0 + $1.minutes } + projected.filter { $0.date == day }.reduce(0) { $0 + $1.minutes }
481:            let limit = task.goalDeadline ?? WorkloadPlan.cutoff(task)
483:                let step = task.step(c.stepId)
484:                let from = c.timeEdit != nil ? c.timeEdit?.start : step?.plannedStart
485:                let to = c.timeEdit != nil ? c.timeEdit?.end : step?.plannedEnd
497:    func applyProgress(_ taskId: String, _ changes: [ProgressChange], options: ActionOptions = ActionOptions()) -> ActionResult 
503:        var draft = task
508:        var requests: [DurationRequest] = []
514:        let resolved = resolveDurations(requests, options)
517:        let now = Date()
518:        let r = commitTasks(label: "진행률 변경") { list in
520:            var t = list[i]
521:            let oldDeadline = t.deadline
523:                let step = t.step(c.stepId)
524:                let original = (step?.plannedDate ?? WorkloadPlan.defaultDay(t)).startOfDay

## FocusMac/AppModel+UI.swift
6:struct ActionPromptHost: ViewModifier 
39:            let lines = r.conflicts.prefix(8).map { c in
47:    func body(content: Content) -> some View 
76:struct DurationPromptView: View 
78:    var questions: [DurationQuestion]
86:    var body: some View 
98:                    var answers: [String: Int] = [:]

## FocusMac/AppModel.swift
6:enum Page: String, CaseIterable, Identifiable 
10:    static let groups: [(String, [Page])] = [
16:    var id: String { rawValue }
18:    var title: String 
31:    var icon: String 
46:struct EditRequest: Identifiable 
47:    let id = UUID()
48:    var task: TaskItem
49:    var isNew: Bool
53:struct AutoPlanRequest: Identifiable 
54:    let id = UUID()
55:    var taskId: String
61:enum ConfirmationKind: Hashable 
84:struct ConfirmationRequest: Identifiable, Equatable 
85:    let id = UUID()
86:    var kind: ConfirmationKind
88:    var title: String
89:    var message: String
91:    var conflicts: [ScheduleConflicts.Conflict] = []
93:    var cancelMessage: String
95:    static func == (a: ConfirmationRequest, b: ConfirmationRequest) -> Bool { a.id == b.id }
99:struct DurationQuestion: Identifiable, Equatable 
101:    var id: String
102:    var title: String
104:    var estimate: Int
108:struct ActionOptions 
109:    var confirmed: Set<ConfirmationKind> = []
111:    var durations: [String: Int]?
113:    init(confirmed: Set<ConfirmationKind> = [], durations: [String: Int]? = nil) 
119:enum ActionResult 
125:    var succeeded: Bool 
130:    var message: String 
140:enum ActionPrompt: Identifiable 
144:    var id: String 
153:struct DurationRequest: Equatable 
154:    var taskId: String
155:    var stepId: String?
156:    var previous: Int
157:    var next: Int
158:    var minutes: Int?
159:    var title: String
160:    var estimate: Int
162:    var key: String { ScheduleConflicts.key(taskId, stepId) }
168:struct FocusSession: Equatable 
169:    var taskId: String?
170:    var stepId: String?
171:    var title: String
172:    var subject: String
173:    var onBreak: Bool = false
175:    var segmentStart: Date?
177:    var phaseEnd: Date?
179:    var pausedRemaining: TimeInterval?
180:    var minutesAtStart: Int
182:    var pomodoro: Bool = true
184:    var isPaused: Bool { pausedRemaining != nil }
188:final class AppModel: ObservableObject 
190:    @Published var tasks: [TaskItem] = []
191:    @Published var prefs = Preferences()
192:    @Published var now = Date()
193:    @Published var page: Page = .today
194:    @Published var editing: EditRequest?
196:    @Published var banner: String?
198:    @Published var toast: String?
199:    @Published var toastQueue: [String] = []
200:    @Published var focus: FocusSession?
202:    @Published var recoveredFocus: FocusSession?
204:    @Published var focusRecoveryStatus = ""
206:    @Published var coachText = ""
207:    @Published var widgetOnTop = true
208:    @Published var showOnboarding = false
209:    @Published var showBriefing = false
210:    @Published var showDayClose = false
212:    @Published var showStudyReview = false
213:    @Published var showReplan = false
214:    @Published var showWorkload = false
215:    @Published var autoPlan: AutoPlanRequest?
217:    @Published var pendingActual: PlanRow?
219:    @Published var prompt: ActionPrompt?
221:    @Published var undoLabel: String?
223:    @Published var backupStatus = ""
225:    @Published var theme = "light"
227:    let store = DataStore()
228:    let undoStack = TaskUndo()
229:    let maintenanceCadence = RefreshCadence()
234:    var lastFocusTick: Date?
235:    var lastFocusStamp: TimeInterval = 0
236:    var activeCheckpoint: PendingFocusSegment?
237:    var checkpointWarning = false
241:    var lastCoachHour: Date?
242:    var lastCoachMessage = ""
243:    var coachCreditDay = Date.distantPast
244:    var coachCredit = 0
245:    var coachExpected = 0
246:    var lastCoachSent = Date.distantPast
249:    var lastBackupAttempt = Date.distantPast
250:    var briefingAttemptDay = Date.distantPast
251:    var notifiedPlanStarts = Set<String>()
254:    var pendingPerform: ((ActionOptions) -> ActionResult)?
255:    var pendingOptions = ActionOptions()
256:    var pendingFinish: ((ActionResult) -> Void)?
258:    var canUndo: Bool 
262:    var dataProtected: Bool { !store.tasksLoaded || !store.prefsLoaded }
264:    init() 
274:    func startup() 
275:        var messages: [String] = []
281:        let (t, taskMessage) = store.loadTasks()
282:        let (p, prefMessage) = store.loadPreferences()
288:        let recovery = recoverDayClose()
290:        let focusRecovery = recoverPendingFocus()
293:            var copy = tasks
312:    func reload() 
313:        let (t, taskMessage) = store.loadTasks()
314:        let (p, prefMessage) = store.loadPreferences()
323:    func tick() 
324:        let current = Date()
326:        let maintenance = maintenanceCadence.due(current)
332:        var changed = checkAlerts(current)
335:                var copy = tasks
353:    func changedTasks() 
354:        var copy = tasks
358:        let result = store.saveTasksResult(tasks)
366:    func task(_ id: String?) -> TaskItem? 
372:    var activeTasks: [TaskItem] { tasks.filter { !$0.archived } }
374:    var todayStudyDay: Date { StudyTime.studyDay(now) }
376:    var checkpointPending: Bool 
381:    var todayClosed: Bool 
382:        let day = todayStudyDay
387:    var canPlanChanges: Bool 
392:    var progressLockMessage: String? 
403:    func saveTasks() -> (committed: Bool, message: String?) 
408:    func save() 
416:    func savePrefs() -> String? 
417:        let error = store.savePreferences(prefs)
423:    func savePrefsQuietly() -> String? 
429:    func commitTasks(label: String?, _ change: (inout [TaskItem]) -> Void) -> (ok: Bool, message: String?) 
430:        let before = tasks
431:        var working = tasks
434:        let result = store.saveTasksResult(working)
448:    func updateUndo() 
453:    func undo() 
459:    func undoLast() -> ActionResult 
461:        var working = tasks
462:        var saveError: String?
463:        let result = undoStack.tryUndo(&working, day: todayStudyDay, focusId: focusLockedTaskId) { proposed in
464:            let r = self.store.saveTasksResult(proposed)
471:            let message = saveError ?? result.message
483:    func run(_ perform: @escaping (ActionOptions) -> ActionResult, onFinish: ((ActionResult) -> Void)? = nil) 
492:        let result = perform(pendingOptions)
506:        let finish = pendingFinish
515:    func answerConfirmation(_ accept: Bool) 
527:    func answerDurations(_ answers: [String: Int]?) 
541:    func notify(_ message: String, silent: Bool = false) 
560:    func dismissToast() 
566:            let next = toastQueue.removeFirst()
582:        let content = UNMutableNotificationContent()
590:    func notify(title: String, body: String) 
595:        let content = UNMutableNotificationContent()
605:    func autoTheme() 
606:        let mode = prefs.themeMode
607:        var next = theme
609:            let hour = DotNetDate.calendar.component(.hour, from: Date())
612:            let dark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
621:    func setThemeMode(_ mode: String) 
628:    func toggleTheme() 
644:    func revealDataFolder() 
650:extension String 
651:    var nilIfEmpty: String? { isEmpty ? nil : self }

## FocusMac/AppModelPhase2.swift
7:extension AppModel 
10:    struct OnboardingAnswers 
11:        var dailyGoalMinutes = 360
12:        var focusMinutes = 25
13:        var breakMinutes = 5
14:        var bedtime = 24 * 60
15:        var wakeUp = 7 * 60
16:        var addSleep = true
17:        var subjects: [String] = []
18:        var classBlocks: [UnavailableBlock] = []
20:        var planStartMinute = 9 * 60
21:        var planEndMinute = 23 * 60
22:        var timetableStartMinute = 360
23:        var askActualDuration = false
24:        var coachEnabled = true
30:    func completeOnboarding(_ a: OnboardingAnswers) 
37:        var blocks: [UnavailableBlock] = []
42:        let existing = prefs.unavailableBlocks
44:            let duplicate = existing.contains { e in
51:        var aliases = prefs.subjectAliases
53:            let name = s.trimmingCharacters(in: .whitespacesAndNewlines)
64:    func skipOnboarding() 
71:    func setTutorialStep(_ step: Int, done: Bool = false) 
78:    func resetAllData() 
93:    func newTask(kind: String, day: Date? = nil) 
94:        let isLife = kind == TaskKinds.life
95:        let storedKind = isLife ? TaskKinds.study : kind
96:        var t = TaskItem.make(kind: storedKind, title: "")
99:        let current = Date()
100:        let base = (day ?? current).startOfDay
101:        var start: Date
108:        let end = start.addingMinutes(60)
122:    func edit(_ id: String) 
131:    func upsert(_ draft: TaskItem) 
132:        let isNew = task(draft.id) == nil
137:    func update(_ id: String, _ change: (inout TaskItem) -> Void) 
139:        var draft = current
142:        let r = commitTaskDetails(draft, isNew: false, previous: current)
146:    func delete(_ id: String) 
147:        let r = deleteTask(id)
151:    func archiveCompleted() 
156:    func toggle(_ row: PlanRow) 
164:    func setStep(_ taskId: String, _ stepId: String, done: Bool) 
169:    func estimateRatio(_ subject: String?) -> (ratio: Double, samples: Int)? 
170:        let learned = AcademicAssistant.learn(tasks, StudyTime.studyDay(Date()))
175:        let expected = learned.reduce(0) { $0 + $1.expected }
176:        let actual = learned.reduce(0) { $0 + $1.actual }

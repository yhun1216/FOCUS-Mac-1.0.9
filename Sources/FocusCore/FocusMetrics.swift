import Foundation

/// One closed (or live) study-day report (Preferences.DayResults).
public struct FocusDayResult: Equatable {
    public var raw: JSONObject

    public init(raw: JSONObject) {
        self.raw = raw
    }

    public init(day: Date, actual: Int, goal: Int, done: Int, total: Int, moved: Int, score: Int, completionRatio: Double?, scoreVersion: Int) {
        var o = JSONObject()
        o.setRequiredDate("Day", day.startOfDay)
        o.setInt("Actual", actual)
        o.setInt("Goal", goal)
        o.setInt("Done", done)
        o.setInt("Total", total)
        o.setInt("Moved", moved)
        o.setInt("Score", score)
        o.setOptionalDate("ClosedAt", nil)
        o.setOptionalInt("HourlyWageAtClose", nil)
        o.setOptionalDouble("CompletionRatio", completionRatio)
        o.setStr("FinalMessage", nil)
        o.setStr("FinalNeutralMessage", nil)
        o.setBool("FinalMessageIsStrong", false)
        o.setOptionalBool("FinalMessageUsesProfanity", nil)
        o.setInt("ScoreVersion", scoreVersion)
        raw = o
    }

    public var day: Date {
        get { raw.date("Day") ?? .distantPast }
        set { raw.setRequiredDate("Day", newValue) }
    }

    public var actual: Int {
        get { raw.int("Actual") ?? 0 }
        set { raw.setInt("Actual", newValue) }
    }

    public var goal: Int {
        get { raw.int("Goal") ?? 0 }
        set { raw.setInt("Goal", newValue) }
    }

    public var done: Int {
        get { raw.int("Done") ?? 0 }
        set { raw.setInt("Done", newValue) }
    }

    public var total: Int {
        get { raw.int("Total") ?? 0 }
        set { raw.setInt("Total", newValue) }
    }

    public var moved: Int {
        get { raw.int("Moved") ?? 0 }
        set { raw.setInt("Moved", newValue) }
    }

    public var score: Int {
        get { raw.int("Score") ?? 0 }
        set { raw.setInt("Score", newValue) }
    }

    public var closedAt: Date? {
        get { raw.date("ClosedAt") }
        set { raw.setOptionalDate("ClosedAt", newValue) }
    }

    public var hourlyWageAtClose: Int? {
        get { raw.int("HourlyWageAtClose") }
        set { raw.setOptionalInt("HourlyWageAtClose", newValue) }
    }

    public var completionRatio: Double? {
        get { raw.double("CompletionRatio") }
        set { raw.setOptionalDouble("CompletionRatio", newValue) }
    }

    public var finalMessage: String? {
        get { raw.str("FinalMessage") }
        set { raw.setStr("FinalMessage", newValue) }
    }

    public var finalNeutralMessage: String? {
        get { raw.str("FinalNeutralMessage") }
        set { raw.setStr("FinalNeutralMessage", newValue) }
    }

    public var finalMessageIsStrong: Bool {
        get { raw.bool("FinalMessageIsStrong") ?? false }
        set { raw.setBool("FinalMessageIsStrong", newValue) }
    }

    public var scoreVersion: Int {
        get { raw.int("ScoreVersion") ?? 0 }
        set { raw.setInt("ScoreVersion", newValue) }
    }
}

/// Independent accounting model. Study records use actual clock timestamps;
/// only attribution of earned study time uses the 06:00 boundary.
public enum FocusMetrics {
    public static func overlap(_ a: Date, _ b: Date, _ c: Date, _ d: Date) -> Double {
        let end = b < d ? b : d
        let start = a > c ? a : c
        return max(0, end.timeIntervalSince(start) / 60)
    }

    /// Keeps the legacy FocusMinutesByDay totals in step with a record change.
    public static func adjustLegacyTotal(_ prefs: inout Preferences, _ r: FocusRecord, _ direction: Int) {
        var totals = prefs.focusMinutesByDay
        var day = StudyTime.studyDay(r.start)
        let last = StudyTime.studyDay(r.end.addingTimeInterval(-0.001))
        while day <= last {
            let key = Fmt.dayKey.string(from: day)
            let m = Int(overlap(r.start, r.end, StudyTime.dayStart(day), StudyTime.dayStart(day.addingDays(1))).rounded(.down))
            totals[key] = max(0, (totals[key] ?? 0) + direction * m)
            day = day.addingDays(1)
        }
        prefs.focusMinutesByDay = totals
    }

    /// Timer minutes on a study day (legacy totals + union of records + live segment).
    public static func actual(_ prefs: Preferences, _ day: Date, live: Date? = nil, now: Date = Date()) -> Int {
        let a = StudyTime.dayStart(day)
        let b = a.addingDays(1)
        let saved = prefs.focusMinutesByDay[Fmt.dayKey.string(from: day)] ?? 0
        let records = prefs.focusRecords
        var intervals = records.map { ($0.start, $0.end) }
        let individuallyRounded = records.reduce(0) { $0 + Int(overlap($1.start, $1.end, a, b).rounded(.down)) }
        if let live { intervals.append((live, now)) }
        return max(0, saved - individuallyRounded) + Int(unionMinutes(intervals, a, b).rounded(.down))
    }

    public static func unionMinutes(_ intervals: [(Date, Date)], _ a: Date, _ b: Date) -> Double {
        StudyMath.unionMinutes(intervals, a, b)
    }

    public static func recordedMinutes(_ prefs: Preferences, _ live: Date?, _ a: Date, _ b: Date) -> Double {
        var intervals = prefs.focusRecords.map { ($0.start, $0.end) }
        if let live { intervals.append((live, b)) }
        return unionMinutes(intervals, a, b)
    }

    /// Union of timed study intervals in [a, b), excluding unavailable time.
    public static func plannedMinutes(_ tasks: [TaskItem], _ prefs: Preferences, _ a: Date, _ b: Date) -> Double {
        var intervals: [(Date, Date)] = []
        for task in tasks where task.countsAsStudy {
            func add(_ step: TaskStep?, _ day: Date) {
                let (s0, e0) = StudyTime.times(task, step)
                if let s = s0, let e = e0, StudyTime.duration(s, e) != nil {
                    intervals.append((day.startOfDay.adding(seconds: s), StudyTime.endAt(day, s, e)))
                }
            }
            let steps = task.steps
            if steps.isEmpty {
                add(nil, WorkloadPlan.defaultDay(task))
            } else {
                for step in steps {
                    add(step, step.plannedDate ?? WorkloadPlan.defaultDay(task))
                }
            }
        }
        var blocks: [(Date, Date)] = []
        let effective = prefs.effectiveBlocks
        var day = a.startOfDay
        while day < b {
            for x in StudyAvailability.slices(effective, day) {
                blocks.append((day.addingMinutes(x.start), day.addingMinutes(x.end)))
            }
            day = day.addingDays(1)
        }
        var edgeSet = Set<Date>()
        for x in intervals + blocks {
            if x.0 > a && x.0 < b { edgeSet.insert(x.0) }
            if x.1 > a && x.1 < b { edgeSet.insert(x.1) }
        }
        edgeSet.insert(a)
        edgeSet.insert(b)
        let edges = edgeSet.sorted()
        var minutes = 0.0
        var j = 0
        while j + 1 < edges.count {
            let start = edges[j]
            let end = edges[j + 1]
            let planned = intervals.contains { $0.0 < end && $0.1 > start }
            let blocked = blocks.contains { $0.0 < end && $0.1 > start }
            if planned && !blocked {
                minutes += end.timeIntervalSince(start) / 60
            }
            j += 1
        }
        return minutes
    }

    public static func calculateScore(_ actual: Int, _ goal: Int, _ completion: Double?) -> Int {
        StudyMath.calculateScore(actual, goal, completion)
    }

    /// Live result for a study day (credit based, ScoreVersion 3).
    public static func result(_ history: [TaskItem], _ prefs: Preferences, _ day: Date) -> FocusDayResult {
        let actual = StudyJournal.credited(history, day)
        return calculateResult(history, day, actual, prefs.goalFor(day), creditBased: true)
    }

    public static func calculateResult(_ tasks: [TaskItem], _ day: Date, _ actual: Int, _ goal: Int, creditBased: Bool = false) -> FocusDayResult {
        let d = day.startOfDay
        let history = tasks.filter(\.countsAsStudy)
        var goals: [DailyStudyGoal] = []
        var moved = 0
        for t in history {
            for g in t.dailyGoals where g.day.startOfDay == d && !g.creditOnly {
                goals.append(g)
            }
            for e in t.postponements where PostponementLog.isManual(e) && PostponementLog.eventDay(e) == d {
                moved += 1
            }
        }
        let done = goals.filter { $0.current >= 100 }.count
        let total = goals.count
        let completion: Double? = total == 0 ? nil : goals.reduce(0.0) { $0 + $1.completion } / Double(total)
        let score = calculateScore(actual, goal, completion)
        return FocusDayResult(day: d, actual: actual, goal: goal, done: done, total: total, moved: moved, score: score, completionRatio: completion, scoreVersion: creditBased ? 3 : 2)
    }

    public static func scoreExplanation(_ version: Int) -> String {
        if version >= 3 {
            return "계획 진척 점수를 보장 · 총 공부시간 60% + 계획 40% 중 더 높은 점수 (06시 기준)"
        }
        if version >= 2 {
            return "계획 진척 점수를 보장 · 시간 60% + 계획 40% 점수가 더 높으면 반영 (공부일 06시 기준)"
        }
        return "시간 달성 60% + 공부일 목표 진척 40% · 오전 6시 기준"
    }

    /// S ≥ 100, A ≥ 90, B ≥ 70, C ≥ 50, D ≥ 20, otherwise F.
    public static func grade(_ score: Int) -> String {
        score >= 100 ? "S" : score >= 90 ? "A" : score >= 70 ? "B" : score >= 50 ? "C" : score >= 20 ? "D" : "F"
    }

    /// Final result written when closing a day. Appends the chosen coach line to
    /// prefs.CoachRecentMessages, like Windows.
    public static func createFinalResult(_ history: [TaskItem], _ prefs: inout Preferences, _ day: Date, now: Date) -> FocusDayResult {
        var result = self.result(history, prefs, day)
        result.closedAt = now
        result.hourlyWageAtClose = prefs.hourlyWage
        var context = ""
        if result.moved > 0 {
            context = "미룬 계획 \(result.moved)회는 다음 배치에서 확인하세요."
        } else if result.total > 0 && result.done == result.total {
            context = "오늘 계획은 모두 완료했습니다."
        }
        var neutral: String
        if result.total == 0 && result.actual == 0 {
            neutral = "공부 기록이나 예정 목표가 없습니다."
        } else {
            var recent = prefs.coachRecentMessages
            neutral = CoachMessages.choose(Double(result.score) / 100, history: &recent)
            prefs.coachRecentMessages = recent
        }
        var finalText = neutral
        if !context.isEmpty {
            neutral += " " + context
            finalText += " " + context
        }
        result.finalNeutralMessage = neutral
        result.finalMessage = finalText
        return result
    }

    public static func displayMessage(_ result: FocusDayResult, _ prefs: Preferences) -> String {
        if result.total == 0 && result.actual == 0 { return "공부 기록이나 예정 목표가 없습니다." }
        if !prefs.coachEnabled { return "공부 피드백이 꺼져 있습니다." }
        if let neutral = result.finalNeutralMessage { return neutral }
        return result.score >= 90 ? "목표를 잘 달성했습니다. 이 흐름을 유지하세요." : "당시 기록을 기준으로 저장된 결산입니다. 다음 공부에서 보완할 점을 확인하세요."
    }
}

public enum CoachMessages {
    static let neutral: [[String]] = [
        ["완료한 공부 분량이 많이 부족합니다. 지금부터 10분만 시작해 봅시다.", "계획과 실행 사이의 차이가 큽니다. 다음 시간은 되찾아요.", "아직 늦지 않았습니다. 가장 작은 단계부터 시작하세요."],
        ["예정 공부량의 일부만 채웠어요. 다시 집중합시다.", "남은 시간이 있습니다. 우선순위 높은 일부터 실행하세요.", "계획을 실제 행동으로 옮길 시간입니다."],
        ["좋은 흐름입니다. 한 단계 더 마무리해 봐요.", "조금 더 집중하면 계획을 따라잡을 수 있습니다.", "지금까지의 노력은 인정합니다. 마무리까지 집중하세요."],
        ["계획대로 잘하고 있습니다. 훌륭해요!", "오늘의 집중력이 빛나고 있습니다. 이대로만 갑시다.", "말보다 행동! 정말 잘하고 있어요."]
    ]

    static let actions: [[String]] = [
        ["지금 책을 펴고 가장 작은 문제 하나부터 시작하세요.", "새 계획을 세우기보다 첫 단계부터 끝내세요.", "남은 시간을 되찾을 수 있습니다.", "10분만 집중하고 다시 실적을 확인해요.", "진척이 누락됐다면 실제 완료분을 반영하세요.", "오늘의 우선순위 하나를 정하고 바로 시작하세요.", "내일로 넘기기 전에 지금 할 수 있는 분량을 확인하세요.", "가장 작은 공부 계획부터 시작하세요.", "완벽하게 하려 하지 말고 일단 진행하세요.", "다음 목표는 작고 구체적으로 잡읍시다."],
        ["다음 공부 구간을 제대로 지켜봅시다.", "기록된 공부량을 조금씩 늘려요.", "공부 계획부터 다시 확인하세요.", "지금 필요한 건 한 단계의 실행입니다.", "우선순위 높은 과제부터 봅시다.", "오늘의 남은 예상 시간을 확인하세요.", "마감 가까운 일을 먼저 처리하세요.", "방해 요소를 잠시 치워보세요.", "진척이 누락됐다면 수정하세요.", "계획을 너무 크게 잡았다면 현실적으로 재조정하세요."],
        ["지금 흐름을 이어가세요.", "다음 단계도 깔끔하게 끝내봅시다.", "남은 목표까지 차근차근 가세요.", "계획된 휴식도 챙기세요.", "공부시간과 완료율을 함께 보세요.", "한 번 더 집중하면 충분히 좋아집니다.", "지금까지의 성과를 이어갑시다.", "현재 계획을 무리 없이 마무리하세요.", "다음 일정도 확인하세요.", "오늘의 작은 진전도 성과입니다."],
        ["이런 하루가 쌓이는 게 가장 강력합니다.", "이대로 계획을 마무리하세요.", "정말 수고 많았어요.", "집중한 만큼 당당하게 쉬세요.", "오늘의 실행력을 기억하세요.", "스스로에게 자랑스러워해도 좋습니다.", "지금처럼 꾸준히 가봅시다.", "계획과 실행이 가까워지고 있어요.", "오늘 노력한 시간을 인정하세요.", "다음 일정도 지금처럼 해냅시다."]
    ]

    static let endings: [[String]] = [
        ["지금 할 수 있는 분량에 집중하세요.", "큰 목표는 작은 실행으로 시작됩니다.", "우선순위를 한 번만 확인해요.", "다음 행동부터 다시 잡아봅시다.", "완벽한 계획보다 작은 진척이 중요합니다.", "계획을 더 현실적인 크기로 나누세요.", "남은 공부를 구체적인 단계로 정리하세요.", "오늘 놓친 구간은 다음 계획에서 보완하세요."],
        ["중요한 것은 다음 단계입니다.", "이제 실행 가능한 구간을 찾아봅시다.", "계획을 하나씩 확인해요.", "마감과 남은 분량을 먼저 살펴보세요.", "미루는 습관은 작은 선택부터 바꿀 수 있습니다.", "할 수 있는 것부터 순서대로 진행해요.", "막힌 부분은 표시하고 다시 돌아오세요.", "진척이 생기면 바로 기록해요."],
        ["작은 진척을 계속 쌓아봅시다.", "다음 계획은 지금의 성과에서 이어가세요.", "어려운 구간도 차근차근 해결해요.", "남은 분량을 확인해 다음 순서를 정하세요.", "리듬을 유지하는 것이 중요합니다.", "복습까지 계획에 반영해 보세요.", "지금까지 한 일을 확인하고 다음 단계를 잡아요.", "매일의 진척이 실력이 됩니다."],
        ["성과는 진척 기록에서 확인할 수 있습니다.", "내일도 현실적인 목표로 시작해요.", "계획을 지킨 자신을 인정하세요.", "필요한 복습만 다음 계획에 남겨두세요.", "매일 같은 완벽함을 요구할 필요는 없어요.", "꾸준한 실행이 가장 중요합니다.", "좋은 흐름을 기억해 두세요.", "계획한 휴식도 존중하세요."]
    ]

    /// Process-wide recent queue (Windows static Recent).
    private static var recent: [String] = []
    private static let lock = NSLock()

    /// Level by ratio: < 0.2 → 0, < 0.6 → 1, < 0.9 → 2, otherwise 3.
    public static func level(_ ratio: Double) -> Int {
        ratio < 0.2 ? 0 : ratio < 0.6 ? 1 : ratio < 0.9 ? 2 : 3
    }

    /// Every composed message of a level (intro + " " + action + " " + ending).
    public static func all(level: Int) -> [String] {
        let l = clamp(level, 0, 3)
        var result: [String] = []
        for intro in neutral[l] {
            for action in actions[l] {
                for ending in endings[l] {
                    result.append(intro + " " + action + " " + ending)
                }
            }
        }
        return result
    }

    /// Chooses a message avoiding the last 20 (process) and `history`; appends to history (max 20).
    public static func choose(_ ratio: Double, previous: String = "", history: inout [String]) -> String {
        let selected = pick(ratio, previous: previous, history: history)
        history.append(selected)
        while history.count > 20 {
            history.removeFirst()
        }
        return selected
    }

    /// Variant without a persisted history.
    public static func choose(_ ratio: Double, previous: String = "") -> String {
        pick(ratio, previous: previous, history: [])
    }

    private static func pick(_ ratio: Double, previous: String, history: [String]) -> String {
        let candidatesAll = all(level: level(ratio))
        lock.lock()
        let recentSnapshot = recent
        lock.unlock()
        var candidates = candidatesAll.filter { m in
            !recentSnapshot.contains(m) && !history.contains(m) && !previous.hasPrefix(m)
        }
        if candidates.isEmpty {
            candidates = candidatesAll.filter { !previous.hasPrefix($0) }
        }
        let selected = candidates.isEmpty ? candidatesAll[0] : candidates[Int.random(in: 0..<candidates.count)]
        lock.lock()
        recent.append(selected)
        while recent.count > 20 {
            recent.removeFirst()
        }
        lock.unlock()
        return selected
    }
}

/// Feedback lines of the 공부 소요시간 dialog (§3.8).
public enum DurationFeedback {
    static let messages: [[String]] = [
        ["0분으로 기록합니다. 실제 소요시간이 맞는지 확인하세요.", "시간을 쓰지 않고 완료한 작업이라면 그대로 저장하세요."],
        ["입력한 시간이 공부시간에 반영됩니다.", "비교할 예상시간이 없으므로 실제 시간을 그대로 기록합니다."],
        ["예상보다 빠르게 마쳤네요. 효율이 좋았어요!", "계획보다 짧게 끝냈네요. 집중 흐름이 좋았다면 다음에도 이어가세요.", "남은 시간을 확보했네요. 끝낸 분량을 기록하고 쉬어도 좋아요.", "예상보다 빨랐습니다. 같은 방식이 도움이 되었는지 기억해 두세요.", "계획보다 여유 있게 마무리했네요. 잘했습니다."],
        ["예상보다 어려웠나 보네요. 다음 계획에 여유 시간을 반영해 보세요.", "시간이 더 필요했네요. 문제 난이도나 방해 요소를 확인해 보세요.", "예상량을 넘었지만 완료했습니다. 다음 계획 시간을 조금 조정해 봅시다.", "더 오래 걸렸네요. 집중 환경이나 계획 크기를 점검해 보세요.", "완료한 것은 성과입니다. 걸린 시간을 다음 예상에 활용하세요."],
        ["예상한 시간에 맞춰 마쳤네요.", "계획한 분량과 시간이 잘 맞았어요.", "예상이 정확했네요. 이 기준을 다음 계획에도 참고하세요.", "계획에 맞춰 잘 끝냈습니다."]
    ]

    /// Category: 0 zero minutes, 1 no estimate, 2 shorter, 3 longer, 4 equal.
    public static func choose(_ category: Int) -> String {
        let list = messages[clamp(category, 0, messages.count - 1)]
        return list[Int.random(in: 0..<list.count)]
    }

    /// Category of the 공부 소요시간 dialog: 0 zero, 1 no estimate, 2 shorter, 3 longer, 4 equal.
    public static func category(minutes: Int, estimate: Int) -> Int {
        if minutes == 0 { return 0 }
        if estimate <= 0 { return 1 }
        return minutes < estimate ? 2 : minutes > estimate ? 3 : 4
    }

    /// " · 예상보다 {d} 짧음|길음" or "".
    public static func suffix(minutes: Int, estimate: Int) -> String {
        if estimate <= 0 || minutes == estimate { return "" }
        return " · 예상보다 \(WorkloadPlan.duration(abs(minutes - estimate))) \(minutes < estimate ? "짧음" : "길음")"
    }

    /// All lines of a category (for tests and previews).
    public static func lines(_ category: Int) -> [String] {
        messages[clamp(category, 0, messages.count - 1)]
    }
}

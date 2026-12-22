import Foundation

/// Read-only, derived from the original schedule and journal (개인화 데이터 §3.22).
public enum Personalization {
    public struct Entry: Equatable {
        public var title: String
        public var subject: String
        public var kind: String
        public var termId: String?
        public var minutes: Int
        public var uses: Int
        public var recent: Date

        public var key: String { Personalization.entryKey(title, subject, kind) }
    }

    public struct Sample: Equatable {
        public var taskId: String
        public var stepId: String?
        public var subject: String
        public var kind: String
        public var type: String
        public var day: Date
        public var expected: Int
        public var actual: Int
    }

    public struct Estimate: Equatable {
        public var subject: String
        public var kind: String
        public var type: String
        public var count: Int
        public var minutes: Int
        public var expected: Int
        public var actual: Int

        public var key: String { Personalization.estimateKey(subject, kind, type) }
    }

    static func clean(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public static func entryKey(_ title: String, _ subject: String, _ kind: String) -> String {
        "entry:" + [clean(title), clean(subject), clean(kind)].joined(separator: "|")
    }

    public static func estimateKey(_ subject: String, _ kind: String, _ type: String) -> String {
        "estimate:" + [clean(subject), clean(kind), clean(type)].joined(separator: "|")
    }

    /// Study type from a title (기출문제, 문제풀이, 오답정리, 예습, 복습, …, 기타).
    public static func type(_ title: String) -> String {
        let name = title.replacingOccurrences(of: " ", with: "").lowercased()
        let pairs: [(String, String)] = [("기출", "기출문제"), ("문제풀이", "문제풀이"), ("문제풀기", "문제풀이"), ("오답", "오답정리"), ("예습", "예습"), ("복습", "복습"), ("시험공부", "시험공부"), ("리포트", "보고서"), ("레포트", "보고서"), ("보고서", "보고서"), ("실습", "실습"), ("발표", "발표"), ("제출", "제출"), ("암기", "암기"), ("작성", "작성"), ("과제", "과제"), ("공부", "공부")]
        for pair in pairs where name.contains(pair.0.lowercased()) {
            return pair.1
        }
        return "기타"
    }

    /// 등록 기억: remembered entries (title/subject/kind) for the Add dialog.
    public static func entries(_ history: [TaskItem], _ prefs: Preferences) -> [Entry] {
        let excluded = Set(prefs.personalizationExcluded)
        let reset = prefs.personalizationResetAt
        let active = prefs.activeTermId
        var order: [String] = []
        var groups: [String: [TaskItem]] = [:]
        for t in history where !t.removedFromSchedule && !t.title.isEmpty {
            if let reset {
                guard let created = t.createdAt, created >= reset else { continue }
            }
            let key = entryKey(t.title, t.subject, t.effectiveKind)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(t)
        }
        func isActive(_ termId: String?) -> Bool {
            guard let termId, !termId.isEmpty, let active else { return false }
            return termId == active
        }
        func stamp(_ t: TaskItem) -> Date {
            t.createdAt ?? t.completedAt ?? t.deadline
        }
        var result: [Entry] = []
        for key in order where !excluded.contains(key) {
            let group = groups[key] ?? []
            guard var item = group.first else { continue }
            for t in group.dropFirst() {
                let a = isActive(t.termId)
                let b = isActive(item.termId)
                if a != b {
                    if a { item = t }
                } else if stamp(t) > stamp(item) {
                    item = t
                }
            }
            result.append(Entry(title: item.title, subject: item.subject, kind: item.effectiveKind, termId: item.termId,
                                minutes: StudyTime.effectiveEstimate(item), uses: group.count, recent: stamp(item)))
        }
        return result.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            let aa = isActive(a.termId)
            let ab = isActive(b.termId)
            if aa != ab { return aa }
            if a.uses != b.uses { return a.uses > b.uses }
            if a.recent != b.recent { return a.recent > b.recent }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// One sample per fully completed 0→100 interval with entered actual segments.
    public static func samples(_ history: [TaskItem], from: Date, until: Date) -> [Sample] {
        var result: [Sample] = []
        for t in history where t.countsAsStudy && !t.removedFromSchedule {
            let steps = t.steps
            let list: [TaskStep?] = steps.isEmpty ? [nil] : steps.map { Optional($0) }
            let goalsAll = t.dailyGoals
            for step in list {
                if let step {
                    if step.effectiveProgress != 100 { continue }
                } else if t.overallProgress != 100 {
                    continue
                }
                let goals = goalsAll.filter { g in
                    guard g.stepId == step?.id, g.day.startOfDay <= until.startOfDay, let segments = g.actualSegments, !segments.isEmpty else { return false }
                    return StudyDuration.valid(g)
                }
                if goals.isEmpty { continue }
                let latest = goals.map { $0.day.startOfDay }.max() ?? .distantPast
                if latest < from.startOfDay { continue }
                var all: [(DailyStudyGoal, StudyDurationSegment)] = []
                for g in goals {
                    for s in g.actualSegments ?? [] {
                        all.append((g, s))
                    }
                }
                all = all.enumerated().sorted { x, y in
                    if x.element.1.from != y.element.1.from { return x.element.1.from < y.element.1.from }
                    if x.element.1.to != y.element.1.to { return x.element.1.to < y.element.1.to }
                    return x.offset < y.offset
                }.map { $0.element }
                var cursor = 0
                var actual = 0
                var expected = 0
                var valid = true
                for (goal, segment) in all {
                    if segment.from != cursor || segment.to > 100 {
                        valid = false
                        break
                    }
                    cursor = segment.to
                    actual += segment.minutes
                    expected += StudyJournal.creditDelta(goal.creditEstimate ?? goal.estimatedMinutes, segment.from, segment.to)
                }
                if !valid || cursor != 100 || expected <= 0 { continue }
                let newest = goals.enumerated().sorted { x, y in
                    if x.element.day != y.element.day { return x.element.day > y.element.day }
                    return x.offset < y.offset
                }.first?.element
                let subject = newest?.creditSubject ?? t.subject
                if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let title = step == nil ? t.title : (step?.title ?? "")
                var kind = type(title)
                if kind == "기타" && step != nil { kind = type(t.title) }
                result.append(Sample(taskId: t.id, stepId: step?.id, subject: subject, kind: t.effectiveKind, type: kind, day: latest, expected: expected, actual: actual))
            }
        }
        return result
    }

    /// 예상시간 학습: median actual minutes of the latest 20 samples per (subject, kind, type).
    public static func learn(_ history: [TaskItem], _ p: Preferences, _ day: Date) -> [Estimate] {
        var first = day.startOfDay.addingDays(-90)
        if let reset = p.personalizationResetAt, StudyTime.studyDay(reset) >= first {
            first = StudyTime.studyDay(reset).addingDays(1)
        }
        let excluded = Set(p.personalizationExcluded)
        var order: [String] = []
        var groups: [String: [Sample]] = [:]
        for s in samples(history, from: first, until: day) where s.actual > 0 && s.actual <= 100000 {
            let key = estimateKey(s.subject, s.kind, s.type)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(s)
        }
        var result: [Estimate] = []
        for key in order where !excluded.contains(key) {
            let group = groups[key] ?? []
            let recent = Array(group.enumerated().sorted { x, y in
                if x.element.day != y.element.day { return x.element.day > y.element.day }
                return x.offset < y.offset
            }.map { $0.element }.prefix(20))
            guard let s = recent.first else { continue }
            let values = recent.map(\.actual).sorted()
            let median = roundAway(Double(values[(values.count - 1) / 2] + values[values.count / 2]) / 2)
            result.append(Estimate(subject: s.subject, kind: s.kind, type: s.type, count: recent.count, minutes: median,
                                   expected: recent.reduce(0) { $0 + $1.expected }, actual: recent.reduce(0) { $0 + $1.actual }))
        }
        return result.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.count != b.count { return a.count > b.count }
            if a.subject != b.subject { return a.subject < b.subject }
            if a.type != b.type { return a.type < b.type }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Estimate for (subject, kind, type of title) with at least 3 samples.
    public static func find(_ estimates: [Estimate], subject: String, kind: String, title: String) -> Estimate? {
        let t = type(title)
        return estimates.first { $0.count >= 3 && clean($0.subject) == clean(subject) && $0.kind == kind && $0.type == t }
    }
}

// MARK: - SubjectRecognition

/// Local dictionary + conservative title-prefix heuristics. Never invents a
/// canonical subject or writes an alias without the user's approval.
public enum SubjectRecognition {
    public struct Match: Equatable {
        public var subject: String?
        public var proposed: String?
        public var ambiguous: Bool
    }

    static let splitPattern = #"^(.{1,50}?)\s+(?:(?:\d+\s*(?:장|단원|주차|강|절))|(?:공부|복습|예습|시험공부|시험|중간고사|기말고사|모의고사|과제|리포트|보고서|레포트|문제\s*풀기|문제풀이|기출|발표|퀴즈|실습|정리|암기|프로젝트|제출|연습|읽기|작성))"#
    static let prefixPattern = #"^(.{0,45}?(?:학|론|영어|물리|화학|MATLAB|매트랩))(?=\s|[-:·]|$|공부|복습|예습|시험|중간고사|기말고사|과제|리포트|보고서|실습|프로젝트)"#

    static let splitRegex = try? NSRegularExpression(pattern: splitPattern, options: [.caseInsensitive])
    static let prefixRegex = try? NSRegularExpression(pattern: prefixPattern, options: [.caseInsensitive])

    /// (whole match, group 1) of the first match.
    static func firstMatch(_ regex: NSRegularExpression?, _ text: String) -> (whole: String, group: String)? {
        guard let regex else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        let whole = ns.substring(with: m.range)
        let g = m.range(at: 1)
        let group = g.location == NSNotFound ? "" : ns.substring(with: g)
        return (whole, group)
    }

    static func normalize(_ value: String) -> String {
        String(value.filter { !$0.isWhitespace }).uppercased()
    }

    static let joinedActivities = ["공부", "복습", "예습", "과제", "시험", "중간", "기말", "리포트", "보고서", "레포트", "문제", "기출", "발표", "퀴즈", "실습", "정리", "암기", "프로젝트", "제출", "연습", "읽기", "작성"]

    static func isDigit(_ c: Character) -> Bool {
        c.unicodeScalars.first.map { $0.properties.generalCategory == .decimalNumber } ?? false
    }

    static func prefix(_ title: String, _ name: String) -> Bool {
        let n = normalize(name)
        let t = normalize(title)
        if n.isEmpty || !t.hasPrefix(n) { return false }
        if t.count == n.count { return true }
        let tail = String(t.dropFirst(n.count))
        if let first = tail.first, isDigit(first) || first.isPunctuation { return true }
        if joinedActivities.contains(where: { tail.hasPrefix($0) }) { return true }
        let raw = Array(title.drop(while: { $0.isWhitespace }))
        var count = 0
        for index in raw.indices where !raw[index].isWhitespace {
            count += 1
            if count == n.count {
                return index + 1 < raw.count && raw[index + 1].isWhitespace
            }
        }
        return false
    }

    static func hasConjunction(_ name: String) -> Bool {
        name.contains(" 및 ") || name.contains(" 그리고 ") || name.contains("/") || name.contains(",") || name.contains("+") || name.contains("&")
    }

    /// A new-subject candidate from the title, or nil.
    public static func candidate(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = firstMatch(splitRegex, trimmed) else {
            // Joined new course name + recognizable activity.
            guard let joined = firstMatch(prefixRegex, trimmed), joined.whole.count != trimmed.count else { return nil }
            let rest = String(trimmed.dropFirst(joined.whole.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let activities = ["공부", "복습", "예습", "시험", "중간고사", "기말고사", "과제", "리포트", "보고서", "실습", "프로젝트", "연습"]
            if !activities.contains(where: { rest.hasPrefix($0) }) { return nil }
            return joined.group.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var name = match.group.trimmingCharacters(in: CharacterSet(charactersIn: " -·:"))
        if hasConjunction(name) { return nil }
        if let p = firstMatch(prefixRegex, name) {
            var proposed = p.group.trimmingCharacters(in: .whitespacesAndNewlines)
            if proposed == "대학" && name.hasPrefix("대학 영어") { proposed = "대학 영어" }
            name = proposed
        }
        if name.isEmpty || !name.contains(where: { $0.isLetter }) || hasConjunction(name) { return nil }
        return name
    }

    /// Recognizes a known subject (or alias) at the start of a title.
    public static func recognize(_ title: String, subjects: [String], aliases: [String: String]) -> Match {
        var names: [(alias: String, subject: String)] = []
        func add(_ alias: String, _ subject: String) {
            if !names.contains(where: { $0.alias == alias && $0.subject == subject }) {
                names.append((alias: alias, subject: subject))
            }
        }
        for s in subjects where !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
            add(v, v)
        }
        for p in aliases.sorted(by: { $0.key < $1.key }) where !p.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !p.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(p.key.trimmingCharacters(in: .whitespacesAndNewlines), p.value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let proposedName = SubjectRecognition.candidate(title)
        let matches = names.filter { prefix(title, $0.alias) }
        if matches.isEmpty { return Match(subject: nil, proposed: proposedName, ambiguous: false) }
        let longest = matches.map { normalize($0.alias).count }.max() ?? 0
        var best: [String] = []
        for m in matches where normalize(m.alias).count == longest {
            if !best.contains(where: { $0.caseInsensitiveCompare(m.subject) == .orderedSame }) {
                best.append(m.subject)
            }
        }
        let normalized = normalize(title.trimmingCharacters(in: .whitespacesAndNewlines))
        let tail = normalized.count > longest ? String(normalized.dropFirst(longest)) : ""
        let raw = Array(title.drop(while: { $0.isWhitespace }))
        var consumed = 0
        var index = 0
        while index < raw.count && consumed < longest {
            if !raw[index].isWhitespace { consumed += 1 }
            index += 1
        }
        let rawTail = index < raw.count ? String(raw[index...]) : ""
        let separators = ["및", "그리고", "/", "+", "&", ",", "와", "과"]
        let multiple = names.contains { x in
            if best.contains(where: { $0.caseInsensitiveCompare(x.subject) == .orderedSame }) { return false }
            if let first = rawTail.first, first.isWhitespace, prefix(String(rawTail.drop(while: { $0.isWhitespace })), x.alias) { return true }
            let alias = normalize(x.alias)
            return separators.contains { tail.contains($0 + alias) }
        }
        if best.count != 1 || multiple { return Match(subject: nil, proposed: proposedName, ambiguous: true) }
        return Match(subject: best[0], proposed: proposedName, ambiguous: false)
    }

    /// Known subject names: active/current term subjects, task subjects, ledger subjects, goals, aliases.
    public static func names(_ history: [TaskItem], _ prefs: Preferences, today: Date = Date()) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ s: String) {
            if s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
            let key = s.lowercased()
            if seen.contains(key) { return }
            seen.insert(key)
            result.append(s)
        }
        for t in prefs.academicPeriods where t.id == prefs.activeTermId || t.covers(today) {
            t.subjects.forEach(add)
        }
        let study = history.filter(\.countsAsStudy)
        study.forEach { add($0.subject) }
        for t in study {
            for g in t.dailyGoals {
                add(g.creditSubject ?? "")
            }
        }
        prefs.subjectGoals.keys.sorted().forEach(add)
        for t in prefs.academicPeriods {
            t.goals.keys.sorted().forEach(add)
        }
        prefs.subjectAliases.keys.sorted().compactMap { prefs.subjectAliases[$0] }.forEach(add)
        return result
    }
}

import Foundation

/// Pure display rules from Windows UI files (DirectedBattery, RiskBadge, Ui.Ordered).
public enum DisplayRules {
    /// DirectedBattery.ColorKey. Countdown: ≤ 2/30 red, ≤ 7/30 orange; progress: ≤ 1/3 red, ≤ 2/3 orange.
    public static func batteryColorKey(_ levelIn: Double, countdown: Bool) -> String {
        let level = clampD(levelIn.isFinite ? levelIn : 0, 0, 1)
        let red = countdown ? 2.0 / 30.0 : 1.0 / 3.0
        let orange = countdown ? 7.0 / 30.0 : 2.0 / 3.0
        return level <= red ? "UrgencyRed" : level <= orange ? "UrgencyOrange" : "UrgencyGreen"
    }

    /// DirectedBattery.FillRect → (x, width). Countdown bars fill from the right.
    public static func fillRect(width: Double, level: Double, fromRight: Bool) -> (x: Double, width: Double) {
        let filled = max(0, width) * clampD(level.isFinite ? level : 0, 0, 1)
        return (fromRight ? max(0, width - filled) : 0, filled)
    }

    /// RiskBadge.Color: any level-3 → UrgencyRed, any level-2 → RiskAmber, else UrgencyGreen.
    public static func riskBadgeColor(critical: Int, tight: Int) -> String {
        critical > 0 ? "UrgencyRed" : tight > 0 ? "RiskAmber" : "UrgencyGreen"
    }

    /// RiskBadge.State: 위험 / 촉박 / 여유.
    public static func riskState(_ level: Int) -> String {
        level >= 3 ? "위험" : level == 2 ? "촉박" : "여유"
    }

    public static func riskStateColor(_ level: Int) -> String {
        riskBadgeColor(critical: level >= 3 ? 1 : 0, tight: level == 2 ? 1 : 0)
    }

    /// Ui.Ordered: incomplete first, then Target(now), then title.
    public static func ordered(_ tasks: [TaskItem], _ now: Date) -> [TaskItem] {
        tasks.enumerated().sorted { x, y in
            let a = x.element
            let b = y.element
            if a.isCompleted != b.isCompleted { return !a.isCompleted }
            let ta = a.target(now)
            let tb = b.target(now)
            if ta != tb { return ta < tb }
            let c = a.title.localizedCompare(b.title)
            if c != .orderedSame { return c == .orderedAscending }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Widget card D-day colour key (§1.4).
    public static func ddayColorKey(kind: String, days: Int) -> String {
        if kind == TaskKinds.study || kind == TaskKinds.life {
            return days < 0 ? "ErrorInk" : "Ink"
        }
        return days <= 2 ? "UrgencyRed" : days <= 7 ? "UrgencyOrange" : days <= 15 ? "UrgencyGreen" : "UrgencyBlue"
    }

    /// Focus countdown "MM:SS" or "HH:MM:SS" (rounded up).
    public static func countdown(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        if s >= 3600 {
            return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// Widget card groups (MainWindow.Widget: WidgetItems / WidgetGroups, §1.3).
public enum WidgetGroups {
    public struct Item: Identifiable, Equatable {
        public var task: TaskItem
        public var plan: StudyPlanRow?

        public var checked: Bool { plan?.checked ?? task.isCompleted }
        public var key: String { plan?.key ?? task.id }
        public var id: String { key }
        public var percent: Int { plan?.percent ?? task.overallProgress }
    }

    public struct Group: Identifiable, Equatable {
        public var kind: String
        /// "할 일", "시험", "과제", "프로젝트" or "내일".
        public var label: String
        public var items: [Item]
        public var preview: Bool

        public var id: String { label }
    }

    /// Items of one kind group: scoped tasks, then (study group) plan rows.
    public static func items(_ tasks: [TaskItem], _ now: Date, kind: String, todayOnly: Bool) -> [Item] {
        let active = tasks.filter { !$0.archived }
        var result = DisplayRules.ordered(active.filter { ScheduleScope.widgetMatches($0, now, todayOnly: todayOnly) && $0.effectiveKind == kind }, now).map { Item(task: $0, plan: nil) }
        if kind == TaskKinds.study {
            let today = StudyTime.studyDay(now)
            let plans = StudyPlanRow.steps(active, today, studyDay: true).filter { p in
                if !todayOnly { return true }
                if p.closedGoal != nil { return p.day == today }
                return StudyTime.coversDay(p.task, p.step, p.day, today)
            }
            let sorted = plans.enumerated().sorted { x, y in
                let a = x.element
                let b = y.element
                if a.checked != b.checked { return !a.checked }
                if a.day != b.day { return a.day < b.day }
                if a.title != b.title { return a.title < b.title }
                return x.offset < y.offset
            }.map { $0.element }
            result.append(contentsOf: sorted.map { Item(task: $0.task, plan: $0) })
        }
        return result
    }

    /// Fixed order 할 일 / 시험 / 과제 / 프로젝트 (+ 내일 preview in 오늘 scope).
    public static func build(_ tasks: [TaskItem], _ now: Date, todayOnly: Bool) -> [Group] {
        var groups: [Group] = []
        for kind in [TaskKinds.study, TaskKinds.exam, TaskKinds.assignment, TaskKinds.project] {
            let list = items(tasks, now, kind: kind, todayOnly: todayOnly)
            if list.isEmpty { continue }
            groups.append(Group(kind: kind, label: kind == TaskKinds.study ? "할 일" : kind, items: list, preview: false))
        }
        let active = tasks.filter { !$0.archived }
        let preview = ScheduleScope.tomorrowPreview(active, now, todayOnly: todayOnly).map { row in
            row.step == nil ? Item(task: row.task, plan: nil) : Item(task: row.task, plan: row)
        }
        if !preview.isEmpty {
            groups.append(Group(kind: TaskKinds.study, label: "내일", items: preview, preview: true))
        }
        return groups
    }

    /// Header count: "{n}개 남음[ · 내일 {k}][ · +{h}개]".
    public static func countText(_ groups: [Group], hidden: Int = 0) -> String {
        let remaining = groups.filter { !$0.preview }.reduce(0) { $0 + $1.items.filter { !$0.checked }.count }
        let tomorrow = groups.filter(\.preview).reduce(0) { $0 + $1.items.count }
        var text = "\(remaining)개 남음"
        if tomorrow > 0 { text += " · 내일 \(tomorrow)" }
        if hidden > 0 { text += " · +\(hidden)개" }
        return text
    }

    /// Order key: rebuild the widget when it changes (minute maintenance).
    public static func orderKey(_ groups: [Group], _ now: Date) -> String {
        var parts: [String] = [Fmt.compactDay.string(from: now), Fmt.compactDay.string(from: StudyTime.studyDay(now))]
        for g in groups {
            for i in g.items {
                parts.append("\(g.label):\(i.key):\(i.checked):\(i.percent)")
            }
        }
        return parts.joined(separator: "|")
    }

    /// Due date used for a card's D-day (§1.4).
    public static func dueDay(_ item: Item, _ now: Date) -> Date {
        if let plan = item.plan {
            if plan.closedGoal != nil { return plan.day }
            return StudyTime.displayDay(plan.task, plan.step, plan.day, now)
        }
        let t = item.task
        if t.effectiveKind == TaskKinds.study {
            let anchor = t.plannedDate ?? t.goalDeadline ?? t.startTime ?? t.deadline
            return StudyTime.displayDay(t, nil, anchor, now)
        }
        return WorkloadPlan.cutoff(t)
    }
}

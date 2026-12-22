import SwiftUI
import FocusCore

// 일정 관리 page state and list logic (ManagerWindow.xaml.cs: scope, filter,
// search, paging, ScheduleEntries, VisibleTask, InlinePlans, ScheduleOrder).

/// Schedule page state remembered for the app's lifetime (Windows keeps it for
/// the manager window's lifetime): kind tab, filter, scope, page, search, expanded plans.
final class ScheduleState: ObservableObject {
    static let shared = ScheduleState()

    static let filterNames = ["전체", "진행 중", "완료", "기한 초과", "보관 항목"]

    /// Selected kind tab (TaskKinds.study / life / assignment / exam / project). No 전체 tab.
    @Published var kind: String = TaskKinds.study
    /// 0 전체 · 1 진행 중 · 2 완료 · 3 기한 초과 · 4 보관 항목.
    @Published var filter: Int = 0
    /// true = 전체 일정 (no date scope).
    @Published var showAll = true
    /// 오늘 scope: follows the study day automatically.
    @Published var followToday = false
    /// Selected list day (midnight) for a single-day scope.
    @Published var listDay: Date = Date().startOfDay
    @Published var page = 0
    /// Search box text (immediate).
    @Published var search = ""
    /// Debounced search text (250 ms) used for filtering.
    @Published var query = ""
    /// Task ids whose 세부계획 are expanded (`_expandedPlans`).
    @Published var expanded: Set<String> = []
    @Published var status = ""
    @Published var statusError = false
    /// ScheduleCardPanel columns for the current list width (2 at ≥ 670).
    @Published var columns = 2

    // Caches (not published; refreshed while rendering).
    struct ConflictCache {
        var tasks: [TaskItem]
        var blocks: [UnavailableBlock]
        var value: [ScheduleConflicts.Conflict]
    }

    struct RiskCache {
        var tasks: [TaskItem]
        var minute: Int
        var value: [String: FocusRisk.Warning]
    }

    var conflictCache: ConflictCache?
    var riskCache: RiskCache?

    var filterName: String {
        let i = max(0, min(ScheduleState.filterNames.count - 1, filter))
        return ScheduleState.filterNames[i]
    }

    /// 오늘 scope button active.
    var todayActive: Bool { !showAll && followToday }

    var scopeTitle: String {
        if showAll { return "전체 일정" }
        if followToday { return "오늘 일정" }
        return Fmt.mdWeekday.string(from: listDay) + " 일정"
    }

    /// SetScope(all, day).
    func setScope(all: Bool, day: Date? = nil) {
        showAll = all
        page = 0
        if all {
            followToday = false
        } else if let day {
            listDay = day.startOfDay
        }
    }

    func setStatus(_ message: String, error: Bool) {
        status = message
        statusError = error
    }

    func updateColumns(_ width: CGFloat) {
        let c = (width - 22) >= 670 ? 2 : 1
        if c != columns { columns = c }
    }

    func toggleExpanded(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }
}

/// One list entry: a task card or a closed daily-goal record (공부 tab).
struct ScheduleEntry: Identifiable {
    var kind: String
    var task: TaskItem?
    var record: StudyPlanRow?

    var id: String {
        if let task { return "t-" + task.id }
        return "r-" + (record?.key ?? "")
    }
}

/// Snapshot of the schedule filters with the Windows visibility rules.
struct ScheduleQuery {
    var history: [TaskItem]
    var kind: String
    var filter: Int
    var showAll: Bool
    var followToday: Bool
    var listDay: Date
    var search: String
    var now: Date

    var trimmedSearch: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    var studyNow: Date { StudyTime.studyDay(now) }
    var planDay: Date { showAll ? studyNow : listDay }
    var planStudyDay: Bool { followToday || showAll }

    func kindMatches(_ k: String) -> Bool { kind == k }

    func searchMatches(_ task: TaskItem) -> Bool {
        let q = trimmedSearch
        if q.isEmpty { return true }
        var fields = [task.title, task.subject, task.effectiveKind]
        fields.append(contentsOf: task.steps.map { $0.title })
        return fields.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    func calendarPlanMatches(_ p: StudyPlanRow) -> Bool {
        if followToday && !showAll {
            if p.closedGoal != nil { return p.day.startOfDay == listDay.startOfDay }
            return StudyTime.coversDay(p.task, p.step, p.day, listDay)
        }
        return ScheduleScope.planMatches(p, showAll ? nil : listDay)
    }

    func planMatches(_ p: StudyPlanRow) -> Bool {
        if !calendarPlanMatches(p) { return false }
        switch filter {
        case 1: return !p.checked
        case 2: return p.checked
        case 3: return !p.checked && StudyTime.isPast(p.task, p.step, p.day, now)
        default: return true
        }
    }

    static func planOrder(_ a: StudyPlanRow, _ b: StudyPlanRow) -> Bool {
        if a.checked != b.checked { return !a.checked }
        if a.day != b.day { return a.day < b.day }
        let sa = a.step?.plannedStart
        let sb = b.step?.plannedStart
        if sa != sb {
            guard let x = sa else { return true }
            guard let y = sb else { return false }
            return x < y
        }
        return a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// InlinePlans: steps of a non-study task (plus closed records) for the scope day.
    func inlinePlans(_ task: TaskItem) -> [StudyPlanRow] {
        if task.effectiveKind == TaskKinds.study { return [] }
        let rows = StudyPlanRow.steps([task], planDay, studyDay: planStudyDay)
        return rows.sorted(by: ScheduleQuery.planOrder)
    }

    /// Inline plans that pass the scope and status filter.
    func visiblePlans(_ task: TaskItem) -> [StudyPlanRow] {
        inlinePlans(task).filter { planMatches($0) }
    }

    func listTasks() -> [TaskItem] {
        ScheduleArchive.listTasks(history, archived: filter == 4)
    }

    func filterMatches(_ t: TaskItem) -> Bool {
        switch filter {
        case 1: return !t.isCompleted
        case 2: return t.isCompleted
        case 3: return t.isOverdue(now)
        default: return true
        }
    }

    func visibleTask(_ t: TaskItem) -> Bool {
        if filter == 4 {
            if !ScheduleArchive.isArchived(t) { return false }
        } else if t.archived || t.removedFromSchedule {
            return false
        }
        if !searchMatches(t) { return false }
        let ownDate: Bool
        if followToday && !showAll {
            if t.effectiveKind == TaskKinds.study {
                ownDate = StudyTime.coversDay(t, nil, WorkloadPlan.defaultDay(t), listDay)
            } else {
                ownDate = StudyTime.studyDay(WorkloadPlan.cutoff(t)) == listDay.startOfDay
            }
        } else {
            ownDate = ScheduleScope.taskMatches(t, showAll ? nil : listDay)
        }
        if ownDate && filterMatches(t) { return true }
        return inlinePlans(t).contains { planMatches($0) }
    }

    static func orderKey(_ t: TaskItem) -> Date {
        if !TaskKinds.deadlineOnly(t.effectiveKind), let s = t.startTime { return s }
        return t.effectiveKind == TaskKinds.study ? WorkloadPlan.defaultDay(t) : t.deadline
    }

    /// ScheduleOrder: incomplete first, then start/default day/deadline, then title.
    static func taskOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.isCompleted != b.isCompleted { return !a.isCompleted }
        let ka = orderKey(a)
        let kb = orderKey(b)
        if ka != kb { return ka < kb }
        return a.title.localizedCompare(b.title) == .orderedAscending
    }

    static func recordOrder(_ a: StudyPlanRow, _ b: StudyPlanRow) -> Bool {
        if a.checked != b.checked { return !a.checked }
        if a.day != b.day { return a.day < b.day }
        return a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// ScheduleEntries.
    func entries() -> [ScheduleEntry] {
        var result: [ScheduleEntry] = []
        let candidates = listTasks()
        for k in TaskKinds.displayOrder where kindMatches(k) {
            let tasks = candidates.filter { $0.displayKind == k && visibleTask($0) }.sorted(by: ScheduleQuery.taskOrder)
            for t in tasks {
                result.append(ScheduleEntry(kind: k, task: t, record: nil))
            }
            if k == TaskKinds.study {
                let records = StudyPlanRow.steps(candidates, planDay, studyDay: planStudyDay)
                    .filter { $0.task.displayKind == k && searchMatches($0.task) && planMatches($0) }
                    .sorted(by: ScheduleQuery.recordOrder)
                for r in records {
                    result.append(ScheduleEntry(kind: k, task: nil, record: r))
                }
            }
        }
        return result
    }

    /// Page capacity: columns × (3 rows for 공부/생활, 2 for the other kinds).
    func capacity(columns: Int) -> Int {
        let rows = (kind == TaskKinds.study || kind == TaskKinds.life) ? 3 : 2
        return max(1, columns) * rows
    }
}

extension AppModel {
    func scheduleQuery(_ s: ScheduleState? = nil) -> ScheduleQuery {
        let st = s ?? ScheduleState.shared
        return ScheduleQuery(history: tasks, kind: st.kind, filter: st.filter, showAll: st.showAll, followToday: st.followToday,
                             listDay: st.listDay, search: st.query, now: now)
    }

    /// ScheduleConflicts.Find over the active schedule (cached until tasks/blocks change).
    func scheduleConflictList() -> [ScheduleConflicts.Conflict] {
        let st = ScheduleState.shared
        let active = activeTasks
        let blocks = prefs.effectiveBlocks
        if let c = st.conflictCache, c.blocks == blocks, c.tasks == active {
            return c.value
        }
        let value = ScheduleConflicts.find(active, blocks)
        st.conflictCache = ScheduleState.ConflictCache(tasks: active, blocks: blocks, value: value)
        return value
    }

    /// Conflicts touching one slot key.
    func scheduleConflicts(for key: String) -> [ScheduleConflicts.Conflict] {
        scheduleConflictList().filter { $0.left.key == key || $0.right.key == key }
    }

    /// FocusRisk.Evaluate grouped by task (first = worst), refreshed each minute.
    func scheduleRiskMap() -> [String: FocusRisk.Warning] {
        let st = ScheduleState.shared
        let active = activeTasks
        let minute = Int(now.timeIntervalSince1970 / 60)
        if let c = st.riskCache, c.minute == minute, c.tasks == active {
            return c.value
        }
        let list = FocusRisk.evaluate(active, prefs.effectiveBlocks, Date(), dailyGoal: prefs.dailyGoalMinutes, actual: creditedLookup(), useFullCapacity: true)
        var map: [String: FocusRisk.Warning] = [:]
        for w in list where map[w.task.id] == nil {
            map[w.task.id] = w
        }
        st.riskCache = ScheduleState.RiskCache(tasks: active, minute: minute, value: map)
        return map
    }

    /// Pre-filled kind and day of 일정 추가 (OpenAddDialog).
    func scheduleAddDefaults() -> (kind: String, day: Date) {
        let st = ScheduleState.shared
        let onSchedule = page == .schedule
        let kind = onSchedule ? st.kind : TaskKinds.study
        let today = Date().startOfDay
        let day = onSchedule && !st.showAll && st.listDay >= today ? st.listDay : today
        return (kind, day)
    }

    /// After 일정 추가: go to the schedule page, the item's kind tab and page, and show the status.
    func scheduleDidAdd(_ taskId: String) {
        guard let t = task(taskId) else { return }
        let st = ScheduleState.shared
        page = .schedule
        st.search = ""
        st.query = ""
        if st.kind != t.displayKind {
            st.kind = t.displayKind
        }
        if !scheduleQuery(st).visibleTask(t) {
            st.filter = 0
            st.setScope(all: true)
        }
        let q = scheduleQuery(st)
        let list = q.entries()
        if let i = list.firstIndex(where: { $0.task?.id == taskId }) {
            st.page = i / q.capacity(columns: st.columns)
        } else {
            st.page = 0
        }
        st.setStatus("'\(t.title)' 추가했어요.", error: false)
    }

    /// 오늘 공부 종료 (EndStudy). The shell turns `showDayClose` / `showStudyReview`
    /// into the 오늘 공부 마감 / 오늘 공부 종료 · 내일 브리핑 dialogs.
    func scheduleEndStudy(_ dialogs: DialogCenter) {
        run({ options in
            self.endStudy(options: options)
        }, onFinish: { result in
            if !result.succeeded && !result.message.isEmpty {
                ScheduleState.shared.setStatus(result.message, error: true)
            }
        })
    }

    /// Runs an action and reports a failure on the schedule status line.
    func scheduleRun(_ perform: @escaping (ActionOptions) -> ActionResult, onSuccess: (() -> Void)? = nil) {
        run(perform, onFinish: { result in
            if result.succeeded {
                onSuccess?()
            } else if !result.message.isEmpty {
                ScheduleState.shared.setStatus(result.message, error: true)
            }
        })
    }
}

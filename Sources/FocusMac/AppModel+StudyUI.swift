import SwiftUI
import Combine
import FocusCore

// Agent D (timetable / calendar / study / analytics / planning) helpers.
// Small additions on top of the phase-1 AppModel API; no logic is invented here.

extension Notification.Name {
    /// Posted by `AppModel.openTodayGoals()` (공부 관리 → "오늘 목표").
    static let focusOpenTodayGoals = Notification.Name("FocusOpenTodayGoals")
}

/// Memo for expensive page data. The cache is invalidated whenever `tasks` or
/// `prefs` change (Combine sinks on the @Published properties) and when the key
/// (minute, options, …) changes. AppModel ticks every second, so without this the
/// timetable / calendar / risk computations would rerun every second.
@MainActor
final class PlanningMemo {
    static let shared = PlanningMemo()

    private(set) var version = 0
    private var attached = false
    private var bag: Set<AnyCancellable> = []
    private var store: [String: (key: String, value: Any)] = [:]

    func attach(_ model: AppModel) {
        if attached { return }
        attached = true
        model.$tasks
            .sink { [weak self] _ in self?.bump() }
            .store(in: &bag)
        model.$prefs
            .sink { [weak self] _ in self?.bump() }
            .store(in: &bag)
    }

    private func bump() {
        version += 1
    }

    /// Returns the cached value of `slot` when `key` (plus the data version) is unchanged.
    func value<T>(_ model: AppModel, slot: String, key: String, compute: () -> T) -> T {
        attach(model)
        let full = "\(version)|" + key
        if let hit = store[slot], hit.key == full, let value = hit.value as? T {
            return value
        }
        let value = compute()
        store[slot] = (key: full, value: value)
        return value
    }
}

extension AppModel {
    /// Pending sheet request for the today page ("goals"). TodayView (Agent B) may read
    /// and clear it on appear; `focusOpenTodayGoals` is posted as well.
    static var pendingTodaySheet: String?

    /// 공부 관리 → "오늘 목표": today page, Goals sheet.
    func openTodayGoals() {
        AppModel.pendingTodaySheet = "goals"
        page = .today
        NotificationCenter.default.post(name: .focusOpenTodayGoals, object: nil)
    }

    /// MainWindow.IsFocusLocked.
    func isFocusLocked(_ task: TaskItem) -> Bool {
        focusLockedTaskId != nil && focusLockedTaskId == task.id
    }

    private var planningMinuteKey: String {
        let stamp = Int(Date().timeIntervalSince1970 / 60)
        return "\(stamp)|\(focusLockedTaskId ?? "-")"
    }

    /// FocusRisk.Assess (all levels), cached per minute and data version.
    func planningRisks() -> [FocusRisk.Warning] {
        PlanningMemo.shared.value(self, slot: "risks", key: planningMinuteKey) {
            riskAssessment()
        }
    }

    /// Risk list in the order of the Windows risk sheet: level bucket, then the effective deadline.
    func planningSortedRisks() -> [FocusRisk.Warning] {
        let list = planningRisks()
        return list.enumerated().sorted { x, y in
            let a = min(2, max(0, x.element.level - 1))
            let b = min(2, max(0, y.element.level - 1))
            if a != b { return a > b }
            let da = AppModel.effectiveDue(x.element.task)
            let db = AppModel.effectiveDue(y.element.task)
            if da != db { return da < db }
            return x.offset < y.offset
        }.map { $0.element }
    }

    /// Personal goal when earlier than the official cutoff, otherwise the cutoff.
    static func effectiveDue(_ task: TaskItem) -> Date {
        let cutoff = WorkloadPlan.cutoff(task)
        if let goal = task.goalDeadline, goal < cutoff { return goal }
        return cutoff
    }

    /// (level ≥ 3, level == 2) counts for the risk badge.
    func planningRiskCounts() -> (critical: Int, tight: Int) {
        let list = planningRisks()
        let critical = list.filter { $0.level >= 3 }.count
        let tight = list.filter { $0.level == 2 }.count
        return (critical, tight)
    }

    /// Tooltip / accessibility text of the risk badge.
    func planningRiskStatus() -> String {
        let c = planningRiskCounts()
        if c.critical > 0 {
            return "마감 위험도 · 위험 \(c.critical)건" + (c.tight > 0 ? " / 촉박 \(c.tight)건" : "")
        }
        if c.tight > 0 {
            return "마감 위험도 · 촉박 \(c.tight)건"
        }
        return "마감 위험도 · 양호"
    }

    /// Current (non-vacation) term for analytics; the active term wins.
    func analyticsTerm(_ today: Date) -> AcademicPeriod? {
        let active = prefs.activeTermId
        let list = prefs.academicPeriods.filter { !$0.vacation && $0.covers(today) }
        if let hit = list.first(where: { $0.id == active }) { return hit }
        return list.first
    }
}

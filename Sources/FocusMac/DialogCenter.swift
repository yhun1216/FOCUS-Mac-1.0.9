import SwiftUI
import FocusCore

/// Every Windows dialog/popup, opened from anywhere with `dialogs.open(...)`.
/// RootView presents `DialogCenter.current` as a sheet through `DialogContent`.
enum FocusDialog: Identifiable, Equatable {
    // Schedule (일정) dialogs
    case add(kind: String?, day: Date?)
    case details(request: EditRequest, focusPlans: Bool)
    case progress(taskId: String, stepId: String?)
    case bulkEdit
    case urgent
    // Study / planning dialogs
    case planHub(taskId: String)
    case autoPlan(taskId: String)
    case replan
    case unavailable
    case movePicker(taskId: String, stepId: String?)
    case risk
    case examMode
    case subjectGoals
    case subjectAliases
    case subjectHistory(subject: String)
    case calendarDay(day: Date)
    case dayDeadlines(day: Date)
    case untimed(weekStart: Date)
    case monthCalendar
    // Today / focus / review dialogs
    case focusTimer
    case focusRecord(recordId: String?)
    case dayClose
    case studyReview(day: Date?)
    case completionHistory
    case reviewHistory
    // Program dialogs
    case onboarding
    case tutorial
    case personalization
    case widgetSettings
    case backup
    case events
    case periods
    case glossary
    case seats(SeatRequest)

    var id: String {
        switch self {
        case .add: return "add"
        case .details(let r, _): return "details-\(r.task.id)"
        case .progress(let t, let s): return "progress-\(t)-\(s ?? "")"
        case .bulkEdit: return "bulkEdit"
        case .urgent: return "urgent"
        case .planHub(let t): return "planHub-\(t)"
        case .autoPlan(let t): return "autoPlan-\(t)"
        case .replan: return "replan"
        case .unavailable: return "unavailable"
        case .movePicker(let t, let s): return "move-\(t)-\(s ?? "")"
        case .risk: return "risk"
        case .examMode: return "examMode"
        case .subjectGoals: return "subjectGoals"
        case .subjectAliases: return "subjectAliases"
        case .subjectHistory(let s): return "subjectHistory-\(s)"
        case .calendarDay(let d): return "calendarDay-\(d.timeIntervalSince1970)"
        case .dayDeadlines(let d): return "dayDeadlines-\(d.timeIntervalSince1970)"
        case .untimed(let d): return "untimed-\(d.timeIntervalSince1970)"
        case .monthCalendar: return "monthCalendar"
        case .focusTimer: return "focusTimer"
        case .focusRecord(let r): return "focusRecord-\(r ?? "new")"
        case .dayClose: return "dayClose"
        case .studyReview(let d): return "studyReview-\(d?.timeIntervalSince1970 ?? 0)"
        case .completionHistory: return "completionHistory"
        case .reviewHistory: return "reviewHistory"
        case .onboarding: return "onboarding"
        case .tutorial: return "tutorial"
        case .personalization: return "personalization"
        case .widgetSettings: return "widgetSettings"
        case .backup: return "backup"
        case .events: return "events"
        case .periods: return "periods"
        case .glossary: return "glossary"
        case .seats(let r): return "seats-\(r.id)"
        }
    }

    static func == (a: FocusDialog, b: FocusDialog) -> Bool {
        a.id == b.id
    }
}

/// Dialog stack. Opening a dialog while one is shown replaces it after a short delay,
/// because macOS cannot present two sheets on one window at once.
@MainActor
final class DialogCenter: ObservableObject {
    @Published var current: FocusDialog?

    func open(_ dialog: FocusDialog) {
        if current == nil {
            current = dialog
            return
        }
        current = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.current = dialog
        }
    }

    func close() {
        current = nil
    }
}

/// Maps a dialog to its view. Each view type is implemented in its area's file.
struct DialogContent: View {
    let dialog: FocusDialog

    var body: some View {
        switch dialog {
        case .add(let kind, let day): AddScheduleDialog(kind: kind, day: day)
        case .details(let request, let focusPlans): DetailsDialog(request: request, focusPlans: focusPlans)
        case .progress(let taskId, let stepId): ProgressDialog(taskId: taskId, stepId: stepId)
        case .bulkEdit: BulkEditDialog()
        case .urgent: UrgentOverviewDialog()
        case .planHub(let taskId): PlanHubDialog(taskId: taskId)
        case .autoPlan(let taskId): AutoPlanDialog(taskId: taskId)
        case .replan: ReplanDialog()
        case .unavailable: UnavailableDialog()
        case .movePicker(let taskId, let stepId): MovePickerDialog(taskId: taskId, stepId: stepId)
        case .risk: RiskDialog()
        case .examMode: ExamModeDialog()
        case .subjectGoals: SubjectGoalsDialog()
        case .subjectAliases: SubjectAliasesDialog()
        case .subjectHistory(let subject): SubjectHistoryDialog(subject: subject)
        case .calendarDay(let day): CalendarDayDialog(day: day)
        case .dayDeadlines(let day): DayDeadlinesDialog(day: day)
        case .untimed(let weekStart): UntimedDialog(weekStart: weekStart)
        case .monthCalendar: MonthCalendarDialog()
        case .focusTimer: FocusTimerDialog()
        case .focusRecord(let recordId): FocusRecordDialog(recordId: recordId)
        case .dayClose: DayCloseDialog()
        case .studyReview(let day): StudyReviewDialog(day: day)
        case .completionHistory: CompletionHistoryDialog()
        case .reviewHistory: ReviewHistoryDialog()
        case .onboarding: OnboardingDialog()
        case .tutorial: TutorialDialog()
        case .personalization: PersonalizationDialog()
        case .widgetSettings: WidgetSettingsDialog()
        case .backup: BackupDialog()
        case .events: EventsDialog()
        case .periods: PeriodsDialog()
        case .glossary: GlossaryDialog()
        case .seats(let r): SeatPlannerView(request: r)
        }
    }
}

extension DialogCenter {
    /// Windows ManagerWindow.ReplanKeys: the seat planner for the given plan keys ("taskId:stepId|parent").
    /// Seats picked by hand need no rest gap (only ⭐ keeps space), so rest is off here.
    func openReplan(_ keys: Set<String>, model: AppModel) {
        guard model.canPlanChanges else {
            model.notify("데이터 복구 또는 결산 복구를 먼저 완료하세요.")
            return
        }
        let policy = RecoveryPlanner.Policy(rest: false, chain: true, manual: true, restMinutes: model.prefs.scheduleRestMinutes)
        open(.seats(SeatRequest(keys: keys, policy: policy, apply: { [weak model] offers in
            guard let model else { return nil }
            let result = model.applyRecoveryPlan(offers, policy: policy)
            switch result {
            case .failed(let message):
                return message
            case .done(let message):
                model.notify(message.isEmpty ? "\(offers.count)개 계획을 다시 배치했어요." : message)
                return nil
            default:
                return nil
            }
        })))
    }
}

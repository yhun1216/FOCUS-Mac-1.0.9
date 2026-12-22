import SwiftUI
import AppKit
import UserNotifications
import FocusCore

enum Page: String, CaseIterable, Identifiable {
    case today, schedule, study, timetable, calendar, focus, notes, review, analytics

    /// Sidebar groups, following the Windows manager rail order.
    static let groups: [(String, [Page])] = [
        ("계획", [.today, .schedule, .study]),
        ("보기", [.timetable, .calendar]),
        ("기록", [.focus, .notes, .review, .analytics])
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "오늘"
        case .schedule: return "일정 관리"
        case .study: return "공부 관리"
        case .timetable: return "주간 시간표"
        case .calendar: return "월간 달력"
        case .focus: return "집중 세션"
        case .notes: return "메모"
        case .review: return "오늘 결산"
        case .analytics: return "성과 분석"
        }
    }

    var icon: String {
        switch self {
        case .today: return "sun.max"
        case .schedule: return "list.bullet.rectangle"
        case .study: return "graduationcap"
        case .timetable: return "calendar.day.timeline.left"
        case .calendar: return "calendar"
        case .focus: return "timer"
        case .notes: return "note.text"
        case .review: return "checkmark.seal"
        case .analytics: return "chart.bar.xaxis"
        }
    }
}

/// What the task editor sheet should open with.
struct EditRequest: Identifiable {
    let id = UUID()
    var task: TaskItem
    var isNew: Bool
}

/// Task to open in the AUTO 계획표 sheet.
struct AutoPlanRequest: Identifiable {
    let id = UUID()
    var taskId: String
}

// MARK: - Action protocol (confirmations and duration prompts)

/// Confirmations that Windows asks with a modal box in the middle of an action.
enum ConfirmationKind: Hashable {
    /// 일정 시간이 겹칩니다 (§3.12): "겹쳐도 저장".
    case conflicts
    /// 고정 일정 변경: "고정된 공부 시간도 직접 변경합니다. 계속할까요?"
    case fixedSlot
    /// 마감 확인 (§3.10): moving work to/after the official date.
    case closeOfficial
    /// 공부 시간 부족 (§3.10 / §3.6).
    case capacity
    /// 고정 일정 변경 (§3.10): "고정된 공부 계획도 선택한 날짜로 직접 이동합니다. 계속할까요?"
    case closeFixed
    /// 기한 확인 (§3.6): session ends after the official deadline / goal.
    case deadline
    /// 공부 마감: stop the running focus session first.
    case stopFocus
    /// 결산 취소 prompt (full or report-only text).
    case cancelClose
    /// 겹침 확인 (§3.15): unresolved items remain.
    case unresolvedReplan
    /// 확인: overwrite an existing alias.
    case overwriteAlias
}

struct ConfirmationRequest: Identifiable, Equatable {
    let id = UUID()
    var kind: ConfirmationKind
    /// Box title (e.g. "고정 일정 변경").
    var title: String
    var message: String
    /// For `.conflicts`: the new overlaps to list ("{A} ↔ {B}", "MM.dd HH:mm – MM.dd HH:mm").
    var conflicts: [ScheduleConflicts.Conflict] = []
    /// Result message when the user declines.
    var cancelMessage: String

    static func == (a: ConfirmationRequest, b: ConfirmationRequest) -> Bool { a.id == b.id }
}

/// One 공부 소요시간 question (§3.8).
struct DurationQuestion: Identifiable, Equatable {
    /// ScheduleConflicts.key(taskId, stepId).
    var id: String
    var title: String
    /// Estimated minutes of the newly finished part (preset of the field).
    var estimate: Int
}

/// Answers and accepted confirmations for one action invocation.
struct ActionOptions {
    var confirmed: Set<ConfirmationKind> = []
    /// nil = not asked yet. Missing key = "예상시간 사용".
    var durations: [String: Int]?

    init(confirmed: Set<ConfirmationKind> = [], durations: [String: Int]? = nil) {
        self.confirmed = confirmed
        self.durations = durations
    }
}

enum ActionResult {
    case done(String)
    case failed(String)
    case needsConfirmation(ConfirmationRequest)
    case needsDurations([DurationQuestion])

    var succeeded: Bool {
        if case .done = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .done(let m), .failed(let m): return m
        case .needsConfirmation(let r): return r.message
        case .needsDurations: return ""
        }
    }
}

/// Prompt the UI must show for a running action (`AppModel.run`).
enum ActionPrompt: Identifiable {
    case confirm(ConfirmationRequest)
    case durations([DurationQuestion])

    var id: String {
        switch self {
        case .confirm(let r): return "confirm-" + r.id.uuidString
        case .durations(let q): return "durations-" + q.map(\.id).joined(separator: ",")
        }
    }
}

/// A Windows DurationRequest: progress rising from `previous` to `next`.
struct DurationRequest: Equatable {
    var taskId: String
    var stepId: String?
    var previous: Int
    var next: Int
    var minutes: Int?
    var title: String
    var estimate: Int

    var key: String { ScheduleConflicts.key(taskId, stepId) }
}

// MARK: - Focus session state

/// Live focus timer (MainWindow.Focus fields). Pomodoro only, like Windows.
struct FocusSession: Equatable {
    var taskId: String?
    var stepId: String?
    var title: String
    var subject: String
    var onBreak: Bool = false
    /// Start of the recording study segment; nil while paused or on break.
    var segmentStart: Date?
    /// End of the current focus or break phase; nil while paused.
    var phaseEnd: Date?
    /// Remaining focus time while paused.
    var pausedRemaining: TimeInterval?
    var minutesAtStart: Int
    /// Kept for the legacy views; Windows has only the pomodoro timer.
    var pomodoro: Bool = true
    var warnedLongFocus = false
    var nextLongPause: Double = 3 * 3600

    var isPaused: Bool { pausedRemaining != nil }
}

@MainActor
final class AppModel: ObservableObject {
    /// Every task (Windows History), including archived and removed ones.
    @Published var tasks: [TaskItem] = []
    @Published var focusMemoTask: TaskItem?
    @Published var prefs = Preferences()
    @Published var now = Date()
    @Published var page: Page = .today
    @Published var editing: EditRequest?
    /// Persistent problem line (data protection, load errors).
    @Published var banner: String?
    /// Current "FOCUS 알림" toast; `toastQueue` holds the next ones.
    @Published var toast: String?
    @Published var toastQueue: [String] = []
    @Published var focus: FocusSession?
    /// Legacy (always nil): Windows recovers focus checkpoints automatically.
    @Published var recoveredFocus: FocusSession?
    /// Focus recovery problem line (집중 기록 복구 보류 …), empty when fine.
    @Published var focusRecoveryStatus = ""
    /// Coach message shown on the today page (§1.15).
    @Published var coachText = ""
    @Published var widgetOnTop = true
    @Published var showOnboarding = false
    @Published var showBriefing = false
    @Published var showDayClose = false
    /// "오늘 공부 종료 · 내일 브리핑" (§3.11) after closing or from "오늘 결산 보기".
    @Published var showStudyReview = false
    @Published var showReplan = false
    @Published var showWorkload = false
    @Published var autoPlan: AutoPlanRequest?
    /// Legacy duration sheet request (see `prompt` for the Windows flow).
    @Published var pendingActual: PlanRow?
    /// Confirmation or duration prompt of the running action (`run`).
    @Published var prompt: ActionPrompt?
    /// Label of the undoable change ("{label} 실행 취소").
    @Published var undoLabel: String?
    /// Last full-backup problem, "" when fine.
    @Published var backupStatus = ""
    /// Resolved theme: "light" or "dark" (theme.txt).
    @Published var theme = "light"
    /// v1.0.9 글꼴 선택: id of the font in use. Views keyed on it rebuild when it changes.
    @Published var fontKey = "round"
    /// v1.0.9 시작 퀘스트 (Windows 1.8.1): shown over the manager; progress is Preferences.TutorialStep.
    @Published var questOn = false
    @Published var questMini = false
    /// 5 = basic quests finished, 16 = all finished (a small dialog is shown).
    @Published var questMilestone: Int?
    var questBase: [Int] = [0, 0, 0]
    /// Menu bar deadline-risk count, refreshed at most once a minute.
    var menuRiskCache: (minute: Int, count: Int)?

    let store = DataStore()
    let undoStack = TaskUndo()
    let maintenanceCadence = RefreshCadence()
    private var timer: Timer?
    private var toastTimer: Timer?

    // Focus internals.
    var lastFocusTick: Date?
    var lastFocusStamp: TimeInterval = 0
    var activeCheckpoint: PendingFocusSegment?
    var checkpointWarning = false
    lazy var focusJournal = FocusRecoveryJournal(url: store.focusRecoveryFile)

    // Coach internals.
    var lastCoachHour: Date?
    var lastCoachMessage = ""
    var coachCreditDay = Date.distantPast
    var coachCredit = 0
    var coachExpected = 0
    var lastCoachSent = Date.distantPast

    // Maintenance internals.
    var lastBackupAttempt = Date.distantPast
    var briefingAttemptDay = Date.distantPast
    var notifiedPlanStarts = Set<String>()

    // Running action.
    var pendingPerform: ((ActionOptions) -> ActionResult)?
    var pendingOptions = ActionOptions()
    var pendingFinish: ((ActionResult) -> Void)?

    var canUndo: Bool {
        undoLabel != nil && !todayClosed && !checkpointPending
    }

    var dataProtected: Bool { !store.tasksLoaded || !store.prefsLoaded }

    init() {
        startup()
        showOnboarding = !prefs.onboardingDone && tasks.isEmpty
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        requestNotificationPermission()
    }

    /// Startup like MainWindow(): staged full restore, load, close recovery, focus recovery, observe.
    func startup() {
        var messages: [String] = []
        do {
            try FullBackup(directory: store.directory).applyPending()
        } catch {
            messages.append("전체 복원 적용 실패: \(error.localizedDescription)")
        }
        let (t, taskMessage) = store.loadTasks()
        let (p, prefMessage) = store.loadPreferences()
        tasks = t
        prefs = p
        applyFontChoice()
        if let taskMessage { messages.append(taskMessage) }
        if let prefMessage { messages.append(prefMessage) }
        now = Date()
        let recovery = recoverDayClose()
        if !recovery.ok { messages.append(recovery.message) }
        let focusRecovery = recoverPendingFocus()
        if !focusRecovery.message.isEmpty { messages.append(focusRecovery.message) }
        if !checkpointPending {
            var copy = tasks
            if StudyJournal.observe(&copy, now) {
                tasks = copy
                _ = store.saveTasksResult(tasks)
            }
        }
        theme = (try? String(contentsOf: store.themeFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "dark" ? "dark" : "light"
        autoTheme()
        banner = messages.isEmpty ? nil : messages.joined(separator: "\n")
        refreshCoachIfEmpty()
        updateUndo()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.dailyBackup(Date())
            if !self.backupStatus.isEmpty { self.notify(self.backupStatus) }
        }
    }

    /// Reloads from disk (after a restore). Clears undo and stops nothing.
    func reload() {
        let (t, taskMessage) = store.loadTasks()
        let (p, prefMessage) = store.loadPreferences()
        tasks = t
        prefs = p
        applyFontChoice()
        undoStack.clear()
        updateUndo()
        banner = [taskMessage, prefMessage].compactMap { $0 }.joined(separator: "\n").nilIfEmpty
    }

    /// One-second loop (MainWindow.Tick).
    func tick() {
        let current = Date()
        now = current
        let maintenance = maintenanceCadence.due(current)
        tickFocus(current)
        questTick()
        if maintenance {
            tickNight(current)
            autoCompleteExams(current)
            autoTheme()
            updateUndo()
        }
        var changed = checkAlerts(current)
        if maintenance {
            if !checkpointPending {
                var copy = tasks
                if StudyJournal.observe(&copy, current) {
                    tasks = copy
                    changed = true
                }
            }
            tickCoach(current)
        }
        if changed {
            changedTasks()
        }
        if maintenance {
            dailyBackup(current)
            maybeBriefing(current)
        }
    }

    /// MainWindow.Changed: observe + save, report failures.
    func changedTasks() {
        var copy = tasks
        if StudyJournal.observe(&copy, Date()) {
            tasks = copy
        }
        let result = store.saveTasksResult(tasks)
        if let message = result.message {
            notify(message)
        }
    }

    // MARK: Lookup and state

    func task(_ id: String?) -> TaskItem? {
        guard let id else { return nil }
        return tasks.first { $0.id == id }
    }

    /// Windows `Tasks`: everything not archived.
    var activeTasks: [TaskItem] { tasks.filter { !$0.archived } }

    var todayStudyDay: Date { StudyTime.studyDay(now) }

    var checkpointPending: Bool {
        if let c = prefs.closeCheckpoint { return c.phase != .closed }
        return false
    }

    var todayClosed: Bool {
        let day = todayStudyDay
        return prefs.dayResults.contains { $0.day.startOfDay == day }
    }

    /// MainWindow.CanPlanChanges.
    var canPlanChanges: Bool {
        store.tasksLoaded && store.prefsLoaded && !checkpointPending
    }

    /// nil when progress may change; otherwise the Windows message.
    var progressLockMessage: String? {
        if checkpointPending || todayClosed {
            return "오늘 결산을 먼저 취소하면 공부 진척을 수정할 수 있습니다."
        }
        return nil
    }

    // MARK: Saving

    /// Saves tasks.json. Returns (committed, message).
    @discardableResult
    func saveTasks() -> (committed: Bool, message: String?) {
        store.saveTasksResult(tasks)
    }

    /// Legacy name: saves and shows a failure as a toast.
    func save() {
        if let message = store.saveTasksResult(tasks).message {
            notify(message)
        }
    }

    /// Saves preferences.json; returns the Windows error text (also shown as a toast).
    @discardableResult
    func savePrefs() -> String? {
        let error = store.savePreferences(prefs)
        if let error { notify(error) }
        return error
    }

    /// Saves preferences without a toast (callers report the message).
    func savePrefsQuietly() -> String? {
        store.savePreferences(prefs)
    }

    /// Applies `change` to the task list, saves, and records undo. Reverts on failure.
    @discardableResult
    func commitTasks(label: String?, _ change: (inout [TaskItem]) -> Void) -> (ok: Bool, message: String?) {
        let before = tasks
        var working = tasks
        change(&working)
        tasks = working
        let result = store.saveTasksResult(working)
        if !result.committed {
            tasks = before
            return (false, result.message ?? "저장 실패")
        }
        if let label {
            undoStack.push(before: before, after: working, day: todayStudyDay, label: label)
            updateUndo()
        }
        return (true, result.message)
    }

    // MARK: Undo (TaskUndo, one stack)

    func updateUndo() {
        undoLabel = undoStack.label(StudyTime.studyDay(Date()))
    }

    /// Menu/shortcut entry (⌘⌥Z): UndoComplete with toasts.
    func undo() {
        _ = undoLast()
    }

    /// UndoComplete: "{label} 실행 취소 완료".
    @discardableResult
    func undoLast() -> ActionResult {
        guard canUndo else { return .failed("실행 취소할 변경이 없습니다.") }
        var working = tasks
        var saveError: String?
        let result = undoStack.tryUndo(&working, day: todayStudyDay, focusId: focusLockedTaskId) { proposed in
            let r = self.store.saveTasksResult(proposed)
            saveError = r.message
            return r.committed
        }
        tasks = working
        updateUndo()
        if !result.ok {
            let message = saveError ?? result.message
            notify(message)
            return .failed(message)
        }
        if let saveError { notify(saveError) }
        notify(result.message)
        return .done(result.message)
    }

    // MARK: Running actions with prompts

    /// Runs an action, presenting confirmations and duration prompts through `prompt`.
    func run(_ perform: @escaping (ActionOptions) -> ActionResult, onFinish: ((ActionResult) -> Void)? = nil) {
        pendingPerform = perform
        pendingOptions = ActionOptions()
        pendingFinish = onFinish
        stepAction()
    }

    private func stepAction() {
        guard let perform = pendingPerform else { return }
        let result = perform(pendingOptions)
        switch result {
        case .needsConfirmation(let request):
            prompt = .confirm(request)
        case .needsDurations(let questions):
            prompt = .durations(questions)
        case .done(let message):
            finishAction(result, message)
        case .failed(let message):
            finishAction(result, message)
        }
    }

    private func finishAction(_ result: ActionResult, _ message: String) {
        let finish = pendingFinish
        pendingPerform = nil
        pendingFinish = nil
        prompt = nil
        if !message.isEmpty { notify(message, silent: true) }
        finish?(result)
    }

    /// Answer for `.confirm`: true continues, false cancels with the request's cancel message.
    func answerConfirmation(_ accept: Bool) {
        guard case .confirm(let request)? = prompt else { return }
        if accept {
            pendingOptions.confirmed.insert(request.kind)
            prompt = nil
            stepAction()
        } else {
            finishAction(.failed(request.cancelMessage), request.cancelMessage)
        }
    }

    /// Answers for `.durations`: key → minutes (missing key = 예상시간 사용); nil = 취소.
    func answerDurations(_ answers: [String: Int]?) {
        guard case .durations? = prompt else { return }
        guard let answers else {
            finishAction(.failed("시간 입력을 취소했습니다."), "시간 입력을 취소했습니다.")
            return
        }
        pendingOptions.durations = answers
        prompt = nil
        stepAction()
    }

    // MARK: Toasts and notifications

    /// Toast ("FOCUS 알림"), auto-closed after 10 s; later messages queue.
    func notify(_ message: String, silent: Bool = false) {
        if message.isEmpty { return }
        if toast == nil {
            showToast(message)
        } else {
            toastQueue.append(message)
        }
        postSystemNotification(message, silent: silent)
    }

    private func showToast(_ message: String) {
        toast = message
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.dismissToast() }
        }
    }

    /// "닫기" or the 10-second timer: shows the next queued toast.
    func dismissToast() {
        toastTimer?.invalidate()
        toastTimer = nil
        if toastQueue.isEmpty {
            toast = nil
        } else {
            let next = toastQueue.removeFirst()
            showToast(next)
        }
    }

    private var notificationsAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private func requestNotificationPermission() {
        guard notificationsAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func postSystemNotification(_ message: String, silent: Bool) {
        guard notificationsAvailable, !(NSApp?.isActive ?? true) else { return }
        let content = UNMutableNotificationContent()
        content.title = "FOCUS 알림"
        content.body = message
        if !silent { content.sound = .default }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Legacy helper (system notification only).
    func notify(title: String, body: String) {
        guard notificationsAvailable else {
            NSSound.beep()
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // MARK: Theme (ThemeMode: manual / time / system)

    /// Applies "time" (light 07:00–19:00) or "system"; "manual" keeps theme.txt.
    func autoTheme() {
        let mode = prefs.themeMode
        var next = theme
        if mode == "time" {
            let hour = DotNetDate.calendar.component(.hour, from: Date())
            next = hour >= 7 && hour < 19 ? "light" : "dark"
        } else if mode == "system" {
            let dark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            next = dark ? "dark" : "light"
        }
        if next != theme {
            theme = next
            writeTheme()
        }
    }

    func setThemeMode(_ mode: String) {
        prefs.themeMode = mode
        savePrefs()
        autoTheme()
    }

    /// Widget ☾/☀ button: toggles and switches to manual mode.
    func toggleTheme() {
        theme = theme == "dark" ? "light" : "dark"
        writeTheme()
        prefs.themeMode = "manual"
        if let error = savePrefsQuietly() {
            notify("테마는 변경했지만 설정을 저장하지 못했습니다: " + error)
        }
    }

    private func writeTheme() {
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try? theme.write(to: store.themeFile, atomically: true, encoding: .utf8)
    }

    // MARK: Data folder actions

    func revealDataFolder() {
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([store.directory])
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

import SwiftUI
import AppKit
import Combine
import FocusCore

// App shell: scenes, the Windows manager window (rail + header), menus, and the
// coordinator that decides which window shows dialogs, prompts and the widget.

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started with `swift run` (no .app bundle) so the window gets focus.
        FocusFont.register()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Windows keeps running with the widget when the manager closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Windows "×": stop focus and save the segment before quitting (also for ⌘Q).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        ShellState.shared?.prepareQuit()
        return .terminateNow
    }

    /// Dock click with nothing visible: show the widget again.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            ShellState.shared?.showWidget()
        }
        return true
    }
}

/// Windows ManagerWindow size rules: 1440×850, minimum 1120×600, clamped to the work area − 16.
enum ShellMetrics {
    static var work: CGRect {
        NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    static var defaultWidth: CGFloat { max(700, min(1440, work.width - 16)) }
    static var defaultHeight: CGFloat { max(440, min(850, work.height - 16)) }
    static var minWidth: CGFloat { max(700, min(1120, work.width - 16)) }
    static var minHeight: CGFloat { max(440, min(600, work.height - 16)) }
}

@main
struct FocusMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var dialogs = DialogCenter()
    @StateObject private var shell = ShellState()

    init() {
        // Fonts must exist before the first scene body is built.
        FocusFont.register()
    }

    private var scheme: ColorScheme {
        model.theme == "dark" ? .dark : .light
    }

    var body: some Scene {
        Window("FOCUS", id: "manager") {
            RootView()
                .id(model.fontKey)
                .environmentObject(model)
                .environmentObject(dialogs)
                .environmentObject(shell)
                .frame(minWidth: ShellMetrics.minWidth, minHeight: ShellMetrics.minHeight)
                .font(FocusFont.font(15))
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
        }
        .defaultSize(width: ShellMetrics.defaultWidth, height: ShellMetrics.defaultHeight)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { shell.openSettings() }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("새 일정") { dialogs.open(.add(kind: nil, day: nil)) }
                    .keyboardShortcut("n")
            }
            // Text fields keep the normal ⌘Z; schedule changes use ⌘⌥Z (Windows Ctrl+Z outside text boxes).
            CommandGroup(after: .undoRedo) {
                Button(model.undoLabel.map { "\($0) 실행 취소" } ?? "일정 변경 실행 취소") { model.undo() }
                    .keyboardShortcut("z", modifiers: [.command, .option])
                    .disabled(!model.canUndo)
            }
            CommandMenu("이동") {
                ForEach(0..<RailPage.navigationOrder.count, id: \.self) { index in
                    Button(RailPage.navigationOrder[index].railCaption) { shell.navigate(RailPage.navigationOrder[index]) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("위젯으로 돌아가기") { shell.returnToWidget() }
            }
            CommandMenu("공부") {
                Button("집중 타이머") { dialogs.open(.focusTimer) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button(model.todayClosed ? "오늘 결산 보기" : "오늘 공부 종료") {
                    model.run { options in model.endStudy(options: options) }
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("오늘 브리핑") { shell.navigate(.today) }
                Button("중요 일정") { dialogs.open(.urgent) }
                Button("월간 달력") { dialogs.open(.monthCalendar) }
                Button("완료 기록") { dialogs.open(.completionHistory) }
            }
        }

        // Dialogs opened while the manager is closed (from the widget) get their own window,
        // like the Windows owned dialogs of the widget (Topmost).
        Window("FOCUS", id: "dialog") {
            DialogWindowHost()
                .id(model.fontKey)
                .environmentObject(model)
                .environmentObject(dialogs)
                .environmentObject(shell)
                .font(FocusFont.font(15))
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        MenuBarExtra {
            MenuBarWidget()
                .id(model.fontKey)
                .environmentObject(model)
                .environmentObject(dialogs)
                .environmentObject(shell)
                .font(FocusFont.font(15))
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
        } label: {
            MenuBarLabel()
                .environmentObject(model)
                .environmentObject(dialogs)
                .environmentObject(shell)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Rail pages (Windows rail: Page + 설정)

enum RailPage: Hashable {
    case page(Page)
    case settings

    /// ⌘1… order: the Windows rail from top to bottom.
    static let navigationOrder: [Page] = [.today, .schedule, .timetable, .calendar, .study, .focus, .notes, .review, .analytics]
}

extension Page {
    /// Header title (PageTitle) per page, exactly as Windows.
    var shellTitle: String {
        switch self {
        case .today: return "오늘의 공부"
        case .schedule: return "일정 관리"
        case .timetable: return "주간 시간표"
        case .calendar: return "월간 시간표"
        case .study: return "공부 관리"
        case .focus: return "집중 세션"
        case .notes: return "메모"
        case .review: return "오늘 결산"
        case .analytics: return "성과 분석"
        }
    }

    /// Rail caption: glyph + three spaces + label.
    var railCaption: String {
        switch self {
        case .today: return "⌂   오늘"
        case .schedule: return "▣   일정 관리"
        case .study: return "▤   공부 관리"
        case .timetable: return "▦   주간 시간표"
        case .calendar: return "▦   월간 시간표"
        case .focus: return "◷   집중 세션"
        case .notes: return "📝   메모"
        case .review: return "✓   오늘 결산"
        case .analytics: return "▥   성과 분석"
        }
    }
}

// MARK: - Shell coordinator

/// Window coordination (one instance, injected into every scene):
/// manager visibility, the widget panel, the dialog window, legacy AppModel flags.
@MainActor
final class ShellState: ObservableObject {
    static weak var shared: ShellState?

    /// 설정 is a rail page in Windows; it is not an AppModel.Page.
    @Published var showSettings = false
    @Published var managerVisible = false
    @Published var dialogWindowOpen = false

    var openWindowAction: OpenWindowAction?
    weak var managerWindow: NSWindow?
    private(set) weak var model: AppModel?
    private(set) weak var dialogs: DialogCenter?
    private var cancellables = Set<AnyCancellable>()
    private var installed = false
    private var launchHandled = false
    private var launchWithManager = false
    private var managerRequested = false

    var railSelection: RailPage {
        if showSettings { return .settings }
        return .page(model?.page ?? .today)
    }

    func install(model: AppModel, dialogs: DialogCenter, openWindow: OpenWindowAction) {
        openWindowAction = openWindow
        if installed { return }
        installed = true
        self.model = model
        self.dialogs = dialogs
        ShellState.shared = self
        launchWithManager = model.showOnboarding
        WidgetPanelController.shared.install(model: model, dialogs: dialogs, shell: self)
        ToastPanelController.shared.install(model: model)
        observe(model: model, dialogs: dialogs)
    }

    private func observe(model: AppModel, dialogs: DialogCenter) {
        dialogs.$current
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.dialogChanged(value) }
            .store(in: &cancellables)
        model.$page
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.showSettings = false }
            .store(in: &cancellables)
        // Legacy flags set by AppModel actions are routed to DialogCenter.
        model.$showOnboarding
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self, let model = self.model else { return }
                model.showOnboarding = false
                self.showManager()
                self.dialogs?.open(.onboarding)
            }
            .store(in: &cancellables)
        model.$showDayClose
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self else { return }
                self.model?.showDayClose = false
                self.dialogs?.open(.dayClose)
            }
            .store(in: &cancellables)
        model.$showStudyReview
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self else { return }
                self.model?.showStudyReview = false
                self.dialogs?.open(.studyReview(day: nil))
            }
            .store(in: &cancellables)
        model.$showBriefing
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self else { return }
                self.model?.showBriefing = false
                self.navigate(.today)
            }
            .store(in: &cancellables)
        model.$showReplan
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self else { return }
                self.model?.showReplan = false
                self.dialogs?.open(.replan)
            }
            .store(in: &cancellables)
        model.$showWorkload
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in
                guard on, let self else { return }
                self.model?.showWorkload = false
                self.navigate(.timetable)
            }
            .store(in: &cancellables)
        model.$autoPlan
            .receive(on: DispatchQueue.main)
            .sink { [weak self] request in
                guard let request, let self else { return }
                self.model?.autoPlan = nil
                self.dialogs?.open(.autoPlan(taskId: request.taskId))
            }
            .store(in: &cancellables)
        model.$editing
            .receive(on: DispatchQueue.main)
            .sink { [weak self] request in
                guard let request, let self else { return }
                self.model?.editing = nil
                if request.isNew {
                    let kind = request.task.isLife ? TaskKinds.life : request.task.effectiveKind
                    self.dialogs?.open(.add(kind: kind, day: request.task.plannedDate ?? request.task.startTime))
                } else {
                    self.dialogs?.open(.details(request: request, focusPlans: false))
                }
            }
            .store(in: &cancellables)
    }

    /// A dialog opened while the manager is closed goes to the "dialog" window.
    private func dialogChanged(_ value: FocusDialog?) {
        guard value != nil else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard let self, self.dialogs?.current != nil else { return }
            if self.managerVisible || self.dialogWindowOpen { return }
            if let action = self.openWindowAction {
                action(id: "dialog")
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: Manager window

    func configureManager(_ window: NSWindow) {
        managerWindow = window
        window.title = "FOCUS"
        window.tabbingMode = .disallowed
        if !launchHandled {
            launchHandled = true
            // Windows starts with the widget only; the manager opens from "FOCUS ↗".
            if !launchWithManager && !managerRequested {
                window.alphaValue = 0
                Task { @MainActor in
                    window.close()
                    window.alphaValue = 1
                }
                return
            }
        }
        window.alphaValue = 1
    }

    func managerAppeared() {
        managerVisible = true
        WidgetPanelController.shared.hideForManager()
    }

    /// Windows: closing the manager exits. On Mac the app keeps running with the widget.
    func managerDisappeared() {
        managerVisible = false
        managerWindow = nil
        showWidget()
    }

    func showManager() {
        managerRequested = true
        WidgetPanelController.shared.hideForManager()
        if let w = managerWindow {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else if let action = openWindowAction {
            action(id: "manager")
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func navigate(_ page: Page) {
        showSettings = false
        model?.page = page
        showManager()
    }

    func openSettings() {
        showManager()
        Task { @MainActor [weak self] in
            self?.showSettings = true
        }
    }

    /// Rail "↗   위젯으로 돌아가기".
    func returnToWidget() {
        if let w = managerWindow {
            w.close()
        } else {
            showWidget()
        }
    }

    func showWidget() {
        WidgetPanelController.shared.showWidget()
    }

    /// Stop focus (saving the segment) before the app quits.
    func prepareQuit() {
        guard let model else { return }
        if model.focusActive {
            model.stopFocus()
        }
        WidgetPanelController.shared.savePlacement()
    }

    /// Widget "×" (프로그램 종료).
    func quit() {
        NSApp.terminate(nil)
    }
}

// MARK: - Window helpers

/// Calls back with the hosting NSWindow once it exists.
struct WindowAccessor: NSViewRepresentable {
    var onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            for _ in 0..<10 {
                if let w = view.window {
                    onWindow(w)
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Manager root (Windows ManagerWindow)

struct RootView: View {
    @State private var focusMemo = ""
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    @Environment(\.openWindow) private var openWindow

    private var scheme: ColorScheme {
        model.theme == "dark" ? .dark : .light
    }

    /// The manager shows dialogs as sheets unless the dialog window already has it.
    private var sheetBinding: Binding<FocusDialog?> {
        Binding<FocusDialog?>(get: {
            shell.dialogWindowOpen ? nil : dialogs.current
        }, set: { value in
            if value == nil && !shell.dialogWindowOpen {
                dialogs.close()
            }
        })
    }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                RailView(compact: geo.size.width < 1050)
                ShellContent()
                    .background(Theme.canvas)
            }
        }
        .foregroundStyle(Theme.ink)
        .sheet(item: sheetBinding) { dialog in
            DialogContent(dialog: dialog)
                .environmentObject(model)
                .environmentObject(dialogs)
                .environmentObject(shell)
                .font(FocusFont.font(15))
                .tint(Theme.accent)
                .preferredColorScheme(scheme)
                .modifier(ActionPromptHost())
        }
        .alert("공부 메모", isPresented: Binding(get: { model.focusMemoTask != nil && dialogs.current == nil }, set: { if !$0 { model.focusMemoTask = nil; focusMemo = "" } })) {
            TextField("다음에 이어서 할 내용", text: $focusMemo)
            Button("메모 추가") {
                if let task = model.focusMemoTask {
                    let note = focusMemo.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !note.isEmpty {
                        let result = model.commitTasks(label: "집중 메모 추가") { list in
                            if let i = list.firstIndex(where: { $0.id == task.id }) {
                                let previous = list[i].notes
                                list[i].updateNotes(previous.isEmpty ? note : previous + "\n" + note)
                            }
                        }
                        if !result.ok { model.notify(result.message ?? "메모 저장 실패") }
                    }
                }
                model.focusMemoTask = nil
                focusMemo = ""
            }
            Button("건너뛰기", role: .cancel) { model.focusMemoTask = nil; focusMemo = "" }
        } message: { Text(model.focusMemoTask?.title ?? "") }
        .modifier(ActionPromptHost(active: dialogs.current == nil))
        .modifier(QuestOverlay())
        .background(WindowAccessor { window in shell.configureManager(window) })
        .onAppear {
            shell.install(model: model, dialogs: dialogs, openWindow: openWindow)
            shell.managerAppeared()
            // Windows 1.8.1: the start quest opens by itself until it is finished or ended.
            if !model.prefs.tutorialDone && !model.showOnboarding && !model.questOn {
                model.startQuest(restart: false)
            }
        }
        .onDisappear {
            shell.managerDisappeared()
        }
    }
}

/// Left rail: Rail background, right border Line, padding 14,16.
struct RailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var shell: ShellState
    var compact: Bool

    private let topPages: [Page] = [.today, .schedule, .timetable, .calendar, .study, .focus, .notes]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            logo
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(topPages) { page in
                        pageButton(page)
                    }
                }
            }
            Divider()
                .padding(.horizontal, 5)
                .padding(.vertical, 9)
            pageButton(.review)
            pageButton(.analytics)
            RailButton(text: "설정", icon: "gearshape", selected: shell.showSettings) {
                shell.showSettings = true
            }
            .questTarget("rail.settings")
            RailButton(text: "위젯으로 돌아가기", icon: "arrow.up.right", selected: false) {
                shell.returnToWidget()
            }
            .questTarget("rail.widget")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .frame(width: compact ? 164 : 202)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { MacSidebarBackground().allowsHitTesting(false) }
        .overlay(alignment: .trailing) {
            Rectangle().fill(MacAppearance.quietBorder).frame(width: 0.75).allowsHitTesting(false)
        }
    }

    private var logo: some View {
        // Wordmark: the app-icon F tile followed by "OCUS" in the same heavy geometric style.
        FocusWordmark(width: compact ? 124 : 158)
            .padding(.leading, 7)
            .padding(.top, 4)
            .padding(.bottom, 22)
    }

    private func pageButton(_ page: Page) -> some View {
        RailButton(text: page.shellTitle == "오늘의 공부" ? "오늘" : page.shellTitle, icon: page.icon, selected: !shell.showSettings && model.page == page) {
            shell.showSettings = false
            model.page = page
        }
        .questTarget("rail.\(page.rawValue)")
    }
}

/// Rail item: Rail / RailInk, RailActive / RailTitle when selected, padding 9,8, margin bottom 4.
struct RailButton: View {
    var text: String
    var icon: String
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Theme.railTitle : Theme.railInk.opacity(0.82))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(text)
                    .font(MacAppearance.controlFont(14, strong: selected))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(selected ? Theme.railTitle : Theme.railInk)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(selected ? Theme.railActive : (hovering ? Theme.railActive.opacity(0.38) : Color.clear),
                        in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(MacAppearance.motion(reduceMotion), value: selected)
        .animation(MacAppearance.motion(reduceMotion), value: hovering)
        .padding(.bottom, 3)
    }
}

/// Content area: margin 22,18,22,16, header row then the page body.
struct ShellContent: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var shell: ShellState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShellHeader()
            if let banner = model.banner {
                BannerView(text: banner)
                    .padding(.bottom, 8)
            }
            pageBody
                .questTarget("page")
                .modifier(MacPageEntrance())
                .id(shell.railSelection)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.leading, 22)
        .padding(.top, 18)
        .padding(.trailing, 22)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var pageBody: some View {
        if shell.showSettings {
            ScrollView(.vertical) {
                SettingsView()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            switch model.page {
            case .today: TodayView()
            case .schedule: ScheduleView()
            case .study: StudyView()
            case .timetable: TimetableView()
            case .calendar: MonthCalendarView()
            case .focus: FocusView()
            case .notes: NotesView()
            case .review: DayReviewView()
            case .analytics: AnalyticsView()
            }
        }
    }
}

/// Header row: date 13 Muted + title 27 SemiBold; right `+ 일정 추가` and `◑  화이트 / 다크`.
struct ShellHeader: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState

    private var title: String {
        shell.showSettings ? "설정" : model.page.shellTitle
    }

    private var showAdd: Bool {
        shell.showSettings || model.page != .schedule
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Fmt.monthDay.string(from: model.now))
                    .font(MacAppearance.controlFont(12))
                    .foregroundStyle(Theme.muted)
                Text(title).ff(28, bold: true).foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 12)
            if model.canUndo, let label = model.undoLabel {
                // Mac hint for Windows Ctrl+Z (outside text boxes).
                Button("↶ \(label) 실행 취소") { model.undo() }
                    .focusButton(size: 13, compact: true)
                    .help("⌘⌥Z")
                    .padding(.trailing, 8)
            }
            if showAdd {
                Button("+ 일정 추가") { dialogs.open(.add(kind: nil, day: nil)) }
                    .focusButton(.primary)
                    .help("⌘N")
                    .questTarget("add")
                    .padding(.trailing, 8)
            }
            Button { model.toggleTheme() } label: {
                Label("화이트 / 다크", systemImage: model.theme == "dark" ? "sun.max" : "moon")
            }
            .focusButton()
            .help("화이트 / 다크 모드 전환")
            .padding(.trailing, 2)
        }
        .padding(.bottom, 10)
    }
}

/// Persistent problem line (data protection, load errors).
struct BannerView: View {
    @EnvironmentObject var model: AppModel
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(text)
                .ff(13)
                .foregroundStyle(model.dataProtected ? Theme.errorInk : Theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("닫기") { model.banner = nil }
                .focusButton(size: 13, compact: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous).strokeBorder(model.dataProtected ? Theme.errorInk : MacAppearance.quietBorder, lineWidth: 1).allowsHitTesting(false))
    }
}

// MARK: - Dialog window (dialogs opened while the manager is closed)

struct DialogWindowHost: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let dialog = dialogs.current {
                DialogContent(dialog: dialog)
                    .id(dialog.id)
            } else {
                Color.clear.frame(width: 320, height: 60)
            }
        }
        .background(Theme.canvas)
        .modifier(ActionPromptHost())
        .background(WindowLevelSetter(floating: true, movable: false, allSpaces: false))
        .onAppear {
            shell.install(model: model, dialogs: dialogs, openWindow: openWindow)
            shell.dialogWindowOpen = true
            NSApp.activate(ignoringOtherApps: true)
            if dialogs.current == nil {
                dismissWindow(id: "dialog")
            }
        }
        .onDisappear {
            shell.dialogWindowOpen = false
            if dialogs.current != nil {
                dialogs.close()
            }
        }
        .onChange(of: dialogs.current?.id) { _, newValue in
            if newValue == nil {
                dismissWindow(id: "dialog")
            }
        }
    }
}

// MARK: - Menu bar

func timerText(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s >= 3600 {
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
    return String(format: "%02d:%02d", s / 60, s % 60)
}


// MARK: - Wordmark
// Ivory badge (corner 16% of height) with "FOCUS" drawn in the app icon's angular
// letter style: navy letters of equal size, the blue middle bar only in F.
// Units follow the design file (cap height 400, stroke 94); see Resources/wordmark.py.

enum FocusBrand {
    static let ivory = Color(red: 0xF6 / 255, green: 0xF0 / 255, blue: 0xE6 / 255)
    static let navy = Color(red: 0x10 / 255, green: 0x23 / 255, blue: 0x52 / 255)
    static let blue = Color(red: 0x00 / 255, green: 0x4A / 255, blue: 0xEA / 255)
}

/// Design-unit geometry of the wordmark.
enum WordmarkGeometry {
    static let capHeight: CGFloat = 400
    static let stroke: CGFloat = 94
    static let bigRadius: CGFloat = 64
    static let smallRadius: CGFloat = 18
    static let endRadius: CGFloat = 10
    static let gap: CGFloat = 70
    static let padX: CGFloat = 100
    static let padY: CGFloat = 80
    static let widths: [CGFloat] = [330, 340, 312, 330, 320]   // F O C U S

    static var badgeWidth: CGFloat {
        widths.reduce(0, +) + gap * 4 + padX * 2
    }

    static var badgeHeight: CGFloat {
        capHeight + padY * 2
    }

    /// Orthogonal polygons as (x, y, corner radius), relative to each letter's top-left.
    static func outlines(_ index: Int) -> (shapes: [[(CGFloat, CGFloat, CGFloat)]], holes: [[(CGFloat, CGFloat, CGFloat)]]) {
        let H = capHeight
        let T = stroke
        let RB = bigRadius
        let RS = smallRadius
        let w = widths[index]
        let a = T * 1.3
        let mid = (H - T) / 2
        switch index {
        case 0:
            return ([[(0, 0, RB), (w, 0, RS), (w, a, RS), (T, a, 0), (T, H, endRadius), (0, H, endRadius)]], [])
        case 1:
            let r = RS * 0.5
            return ([[(0, 0, RB), (w, 0, RS), (w, H, RB), (0, H, RS)]],
                    [[(T, T, r), (w - T, T, r), (w - T, H - T, r), (T, H - T, r)]])
        case 2:
            return ([[(0, 0, RB), (w, 0, RS), (w, T, RS), (T, T, 0), (T, H - T, 0), (w, H - T, RS), (w, H, RS), (0, H, RB)]], [])
        case 3:
            return ([[(0, 0, RS), (T, 0, RS), (T, H - T, 0), (w - T, H - T, 0), (w - T, 0, RS), (w, 0, RS), (w, H, RB), (0, H, RB)]], [])
        default:
            return ([[(0, 0, RB), (w, 0, RS), (w, T, RS), (T, T, 0), (T, mid, 0), (w, mid, RS), (w, H, RB), (0, H, RS),
                      (0, H - T, RS), (w - T, H - T, 0), (w - T, mid + T, 0), (0, mid + T, RS)]], [])
        }
    }
}

/// Adds a closed orthogonal polygon with rounded corners (exact tangent arcs).
private func addRoundedPolygon(_ path: inout Path, _ pts: [(CGFloat, CGFloat, CGFloat)], origin: CGPoint, scale: CGFloat) {
    guard pts.count >= 3 else { return }
    func point(_ i: Int) -> CGPoint {
        let p = pts[(i + pts.count) % pts.count]
        return CGPoint(x: origin.x + p.0 * scale, y: origin.y + p.1 * scale)
    }
    let first = point(0)
    let last = point(pts.count - 1)
    path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
    for i in 0..<pts.count {
        let corner = point(i)
        let next = point(i + 1)
        let radius = pts[i].2 * scale
        if radius > 0 {
            path.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        } else {
            path.addLine(to: corner)
        }
    }
    path.closeSubpath()
}

/// Navy letters (O's counter is cut out with even-odd fill).
struct WordmarkLetters: Shape {
    func path(in rect: CGRect) -> Path {
        let g = WordmarkGeometry.self
        let scale = rect.width / g.badgeWidth
        var path = Path()
        var x = g.padX
        for i in 0..<g.widths.count {
            let origin = CGPoint(x: rect.minX + x * scale, y: rect.minY + g.padY * scale)
            let o = g.outlines(i)
            for shape in o.shapes {
                addRoundedPolygon(&path, shape, origin: origin, scale: scale)
            }
            for hole in o.holes {
                addRoundedPolygon(&path, hole, origin: origin, scale: scale)
            }
            x += g.widths[i] + g.gap
        }
        return path
    }
}

/// Blue middle bar of the F.
struct WordmarkBar: Shape {
    func path(in rect: CGRect) -> Path {
        let g = WordmarkGeometry.self
        let scale = rect.width / g.badgeWidth
        let x = g.padX + g.stroke + 20
        let y = g.padY + g.capHeight * 0.40
        let bar = CGRect(x: rect.minX + x * scale, y: rect.minY + y * scale,
                         width: 180 * scale, height: g.stroke * 0.86 * scale)
        return Path(roundedRect: bar, cornerRadius: 16 * scale, style: .continuous)
    }
}

struct FocusWordmark: View {
    var width: CGFloat

    var body: some View {
        let g = WordmarkGeometry.self
        let height = width * g.badgeHeight / g.badgeWidth
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
                .fill(FocusBrand.ivory)
            WordmarkLetters()
                .fill(FocusBrand.navy, style: FillStyle(eoFill: true))
            WordmarkBar()
                .fill(FocusBrand.blue)
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("FOCUS")
    }
}

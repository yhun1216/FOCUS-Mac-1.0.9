import SwiftUI
import AppKit
import Combine
import FocusCore

// Windows widget (MainWindow, §1.1–1.12): a borderless always-on-top panel that sizes
// itself to its content, anchored top-right of the work area (inset 8) unless dragged.

// MARK: - Panel plumbing

/// Borderless panel that can take keyboard focus (duration prompts) without activating the app.
final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click act immediately on a non-key panel (buttons, double-click on cards).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct WidgetSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

@MainActor
final class WidgetPanelController {
    static let shared = WidgetPanelController()

    private(set) var panel: WidgetPanel?
    private weak var model: AppModel?
    private weak var dialogs: DialogCenter?
    private weak var shell: ShellState?
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?

    /// Not dragged: top-right of the work area, inset 8.
    private(set) var anchored = true
    private var pendingTopLeft: NSPoint?
    private var hiddenForManager = false
    private(set) var hiddenForFullscreen = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var lastSize = CGSize(width: 600, height: 86)

    func install(model: AppModel, dialogs: DialogCenter, shell: ShellState) {
        guard panel == nil else { return }
        self.model = model
        self.dialogs = dialogs
        self.shell = shell
        let p = WidgetPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 86),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.isReleasedWhenClosed = false
        p.title = "FOCUS"
        let root = WidgetRoot()
            .environmentObject(model)
            .environmentObject(dialogs)
            .environmentObject(shell)
            .font(FocusFont.font(15))
            .tint(Theme.accent)
        let host = FirstMouseHostingView(rootView: AnyView(root))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 86)
        p.contentView = host
        panel = p
        applyPrefs()
        restorePlacement()
        model.$prefs
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyPrefs() }
            .store(in: &cancellables)
        model.$theme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyPrefs() }
            .store(in: &cancellables)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkFullscreen() }
        }
        updateVisibility()
    }

    private func applyPrefs() {
        guard let panel, let model else { return }
        panel.alphaValue = CGFloat(model.prefs.opacity)
        panel.appearance = NSAppearance(named: model.theme == "dark" ? .darkAqua : .aqua)
        // Without fullScreenAuxiliary the panel stays out of other apps' full-screen spaces.
        if model.prefs.hideFullscreen {
            panel.collectionBehavior = [.canJoinAllSpaces]
        } else {
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
    }

    // MARK: Visibility

    func showWidget() {
        hiddenForManager = false
        updateVisibility()
    }

    /// "FOCUS ↗" hides the widget while the manager is open.
    func hideForManager() {
        hiddenForManager = true
        updateVisibility()
    }

    private func updateVisibility() {
        guard let panel else { return }
        let hidden = hiddenForManager || hiddenForFullscreen
        ToastPanelController.shared.setSuppressed(hiddenForFullscreen)
        if hidden {
            if panel.isVisible { panel.orderOut(nil) }
        } else {
            if !panel.isVisible {
                resize(lastSize)
                panel.orderFrontRegardless()
            }
        }
    }

    // MARK: Size and position

    private var currentScreen: NSScreen? {
        panel?.screen ?? screenForPrefs() ?? NSScreen.main
    }

    private func screenId(_ screen: NSScreen) -> String {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.stringValue ?? "main"
    }

    private func screenForPrefs() -> NSScreen? {
        guard let id = model?.prefs.monitorId, !id.isEmpty else { return nil }
        return NSScreen.screens.first { screenId($0) == id }
    }

    /// Work area available to the widget (Windows: work area − 16 in each direction).
    func availableArea() -> CGSize {
        let vis = currentScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGSize(width: max(1, vis.width - 16), height: max(1, vis.height - 16))
    }

    func resize(_ sizeIn: CGSize) {
        guard let panel, sizeIn.width > 1, sizeIn.height > 1 else { return }
        lastSize = sizeIn
        guard let screen = currentScreen else { return }
        let vis = screen.visibleFrame
        let w = min(ceil(sizeIn.width), max(1, vis.width - 16))
        let h = min(ceil(sizeIn.height), max(1, vis.height - 16))
        var frame: NSRect
        if anchored {
            frame = NSRect(x: vis.maxX - 8 - w, y: vis.maxY - 8 - h, width: w, height: h)
        } else {
            let topLeft = pendingTopLeft ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
            pendingTopLeft = nil
            var x = topLeft.x
            var top = topLeft.y
            x = min(max(x, vis.minX), max(vis.minX, vis.maxX - w))
            top = min(max(top, vis.minY + h), vis.maxY)
            frame = NSRect(x: x, y: top - h, width: w, height: h)
        }
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
        }
    }

    private var modeKey: String {
        guard let model else { return "basic" }
        if model.prefs.miniWidget { return "mini" }
        return model.prefs.collapsed ? "fold" : "basic"
    }

    /// Placements per monitor per mode ("{deviceId}|basic|fold|mini").
    func savePlacement() {
        guard let panel, let model, let screen = panel.screen ?? currentScreen else { return }
        let vis = screen.visibleFrame
        let id = screenId(screen)
        var all = model.prefs.placements
        all[id + "|" + modeKey] = MonitorPlacement(x: panel.frame.minX - vis.minX, y: vis.maxY - panel.frame.maxY,
                                                   width: panel.frame.width, height: panel.frame.height,
                                                   custom: false, anchored: anchored)
        model.prefs.placements = all
        model.prefs.monitorId = id
        _ = model.savePrefsQuietly()
    }

    func restorePlacement() {
        guard let model, let screen = currentScreen else { return }
        let vis = screen.visibleFrame
        let id = screenId(screen)
        let placement = model.prefs.placements[id + "|" + modeKey] ?? model.prefs.placements[id]
        if let placement, !placement.anchored {
            anchored = false
            pendingTopLeft = NSPoint(x: vis.minX + placement.x, y: vis.maxY - placement.y)
        } else {
            anchored = true
            pendingTopLeft = nil
        }
        resize(lastSize)
    }

    /// "위젯 크기 초기화 후 적용".
    func resetPlacement() {
        anchored = true
        pendingTopLeft = nil
        savePlacement()
        resize(lastSize)
    }

    func toggleMini() {
        guard let model else { return }
        savePlacement()
        model.prefs.miniWidget.toggle()
        if let error = model.savePrefsQuietly() { model.notify(error) }
        restorePlacement()
    }

    func toggleFold() {
        guard let model else { return }
        savePlacement()
        model.prefs.collapsed.toggle()
        if let error = model.savePrefsQuietly() { model.notify(error) }
        restorePlacement()
    }

    // MARK: Drag (header or mini bar)

    func dragChanged() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragStartMouse == nil {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
        }
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x - startMouse.x, y: startOrigin.y + mouse.y - startMouse.y))
    }

    func dragEnded() {
        guard let panel else { return }
        dragStartMouse = nil
        dragStartOrigin = nil
        anchored = false
        pendingTopLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        resize(lastSize)
        savePlacement()
    }

    // MARK: Full screen (§1.9)

    private func checkFullscreen() {
        guard let model, let shell else { return }
        var covered = false
        if model.prefs.hideFullscreen && !shell.managerVisible && !shell.dialogWindowOpen && dialogs?.current == nil {
            covered = fullscreenAppInFront()
        }
        if covered != hiddenForFullscreen {
            hiddenForFullscreen = covered
            updateVisibility()
        }
    }

    /// The front app (not FOCUS, Finder or the Dock) has a normal-layer window covering
    /// the widget's whole screen (±2 px).
    private func fullscreenAppInFront() -> Bool {
        guard let screen = currentScreen,
              let front = NSWorkspace.shared.frontmostApplication else { return false }
        if front.processIdentifier == ProcessInfo.processInfo.processIdentifier { return false }
        let ignored = ["com.apple.finder", "com.apple.dock", "com.apple.WindowManager"]
        if let bundle = front.bundleIdentifier, ignored.contains(bundle) { return false }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        let target = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        for info in list {
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? -1
            if pid != front.processIdentifier { continue }
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            if layer != 0 { continue }
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
            if abs(rect.minX - target.minX) <= 2 && abs(rect.minY - target.minY) <= 2
                && abs(rect.width - target.width) <= 2 && abs(rect.height - target.height) <= 2 {
                return true
            }
        }
        return false
    }
}

// MARK: - Toast ("FOCUS 알림", §1.12)

@MainActor
final class ToastPanelController {
    static let shared = ToastPanelController()

    private var panel: WidgetPanel?
    private var host: FirstMouseHostingView<AnyView>?
    private weak var model: AppModel?
    private var cancellables = Set<AnyCancellable>()
    private var suppressed = false

    func install(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        model.$toast
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        model.$theme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    /// Hidden while the widget is hidden by a full-screen app; shown again afterwards.
    func setSuppressed(_ value: Bool) {
        if suppressed == value { return }
        suppressed = value
        refresh()
    }

    private func makePanel() -> WidgetPanel {
        if let panel { return panel }
        let p = WidgetPanel(contentRect: NSRect(x: 0, y: 0, width: 330, height: 120),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let h = FirstMouseHostingView(rootView: AnyView(EmptyView()))
        h.sizingOptions = []
        p.contentView = h
        panel = p
        host = h
        return p
    }

    private func refresh() {
        guard let model else { return }
        guard let text = model.toast, !suppressed else {
            panel?.orderOut(nil)
            return
        }
        let p = makePanel()
        guard let host else { return }
        p.appearance = NSAppearance(named: model.theme == "dark" ? .darkAqua : .aqua)
        let view = ShellToastView(text: text) { [weak model] in
            model?.dismissToast()
        }
        .environment(\.colorScheme, model.theme == "dark" ? .dark : .light)
        host.rootView = AnyView(view)
        host.frame = NSRect(x: 0, y: 0, width: 330, height: 400)
        host.layoutSubtreeIfNeeded()
        let height = max(60, ceil(host.fittingSize.height))
        let area = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = NSRect(x: area.maxX - 342, y: area.maxY - 16 - height, width: 330, height: height)
        p.setFrame(frame, display: true)
        host.frame = NSRect(x: 0, y: 0, width: 330, height: height)
        p.orderFrontRegardless()
    }
}

/// Ui.Panel (Canvas, radius 4, padding 10, Line border): title, message, 닫기.
struct ShellToastView: View {
    var text: String
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("FOCUS 알림").ff(15, bold: true).foregroundStyle(Theme.ink)
            Text(text)
                .ff(13)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .padding(.bottom, 8)
            Button("닫기", action: onClose)
                .focusButton(size: 13, compact: true)
        }
        .padding(10)
        .frame(width: 330, alignment: .leading)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Widget content

/// Card data for one widget item (CreateCard / CreateStudyCard).
struct WidgetCardInfo: Identifiable {
    var id: String
    var task: TaskItem
    var plan: StudyPlanRow?
    var title: String
    var secondary: String?
    var due: Date
    var percent: Int
    var kind: String
    var tooltip: String
    var minWidth: Double

    static func make(_ item: WidgetGroups.Item, now: Date, prefs: Preferences) -> WidgetCardInfo {
        if let plan = item.plan {
            return makePlan(item, plan, now: now, prefs: prefs)
        }
        let task = item.task
        let due: Date
        if task.effectiveKind == TaskKinds.study {
            due = StudyTime.displayDay(task, nil, WorkloadPlan.defaultDay(task), now)
        } else {
            due = WorkloadPlan.cutoff(task)
        }
        var tip = task.title + "\n" + task.scheduleText + "\n진행률 \(task.overallProgress)%"
        if task.goalDeadline != nil { tip += "\n" + task.goalText }
        if task.totalEstimatedMinutes > 0 {
            tip += "\n예상 " + WorkloadPlan.duration(task.totalEstimatedMinutes) + " · 남은 " + WorkloadPlan.duration(task.remainingEstimatedMinutes)
        }
        if StudyTime.slotMinutes(task) > 0 { tip += "\n배정 " + StudyTime.slotLabel(task) }
        let postponed = PostponementLog.total(task)
        if postponed > 0 { tip += "\n" + PostponementLog.badge(postponed) }
        tip += "\n더블 클릭: 진행률 수정 · 우클릭: 상세 메뉴"
        let percent = min(100, max(0, task.overallProgress))
        return WidgetCardInfo(id: item.id, task: task, plan: nil, title: task.title, secondary: nil, due: due,
                              percent: percent, kind: task.displayKind, tooltip: tip,
                              minWidth: minimumWidth(due: due, now: now, percent: percent, secondary: false, prefs: prefs))
    }

    private static func makePlan(_ item: WidgetGroups.Item, _ plan: StudyPlanRow, now: Date, prefs: Preferences) -> WidgetCardInfo {
        let slot = StudyTime.times(plan.task, plan.step)
        let closed = plan.closedGoal != nil
        let due = closed ? plan.day : StudyTime.displayDay(plan.task, plan.step, plan.day, now)
        let title = closed ? plan.title : (plan.step != nil ? plan.task.title : plan.title)
        var tip = plan.title + "\n" + Fmt.md.string(from: plan.day) + " " + StudyTime.range(slot.0, slot.1)
        tip += "\n진행률 \(plan.percent)% · 남은 " + WorkloadPlan.duration(plan.minutes)
        if plan.postponedCount > 0 { tip += "\n" + PostponementLog.badge(plan.postponedCount) }
        tip += closed ? "\n마감된 공부 기록" : "\n더블 클릭: 진행률 수정 · 우클릭: 상세 메뉴"
        let secondary = closed ? nil : plan.step?.title
        let percent = min(100, max(0, plan.percent))
        return WidgetCardInfo(id: item.id, task: plan.task, plan: plan, title: title, secondary: secondary, due: due,
                              percent: percent, kind: plan.task.displayKind, tooltip: tip,
                              minWidth: minimumWidth(due: due, now: now, percent: percent, secondary: secondary != nil, prefs: prefs))
    }

    /// MinWidth = ceil(max(metrics width + 12, TitleSize × 9.5 + 12 for step cards)).
    private static func minimumWidth(due: Date, now: Date, percent: Int, secondary: Bool, prefs: Preferences) -> Double {
        let size = max(12, prefs.remainingSize)
        let metrics = WidgetMetrics.textWidth(StudyTime.dday(due, now), size: size) + 6 + WidgetMetrics.textWidth("\(percent)%", size: size)
        let step = secondary ? prefs.titleSize * 9.5 + 12 : 0
        return (max(metrics + 12, step)).rounded(.up)
    }
}

enum WidgetMetrics {
    static func nsFont(_ size: Double, bold: Bool) -> NSFont {
        let name = bold ? "FocusRound-SemiBold" : "FocusRound-Regular"
        return NSFont(name: name, size: CGFloat(size)) ?? NSFont.systemFont(ofSize: CGFloat(size), weight: bold ? .semibold : .regular)
    }

    static func textWidth(_ text: String, size: Double, bold: Bool = true) -> Double {
        let attributes: [NSAttributedString.Key: Any] = [.font: nsFont(size, bold: bold)]
        return Double((text as NSString).size(withAttributes: attributes).width).rounded(.up)
    }

    static func lineHeight(_ size: Double, bold: Bool = true) -> Double {
        let font = nsFont(size, bold: bold)
        return Double(ceil(font.ascender - font.descender + font.leading))
    }

    /// cellHeight = max(38, card height + 1).
    static func cellHeight(_ prefs: Preferences) -> Double {
        let card = 2 + lineHeight(prefs.titleSize) + 1 + lineHeight(max(12, prefs.remainingSize)) + 2
        return max(38, card.rounded(.up) + 1)
    }

    /// Theme brush by Windows resource key.
    static func color(_ key: String) -> Color {
        switch key {
        case "UrgencyRed": return Theme.tone(.red)
        case "UrgencyOrange": return Theme.tone(.orange)
        case "UrgencyGreen": return Theme.tone(.green)
        case "UrgencyBlue": return Theme.tone(.blue)
        case "ErrorInk": return Theme.errorInk
        case "RiskAmber": return Theme.riskAmber
        case "Muted": return Theme.muted
        default: return Theme.ink
        }
    }

    static func kindInk(_ kind: String) -> Color {
        kind == TaskKinds.life ? Theme.muted : Theme.ink(kind)
    }

    static func kindSection(_ kind: String) -> Color {
        kind == TaskKinds.life ? Theme.cardFill : Theme.section(kind)
    }
}

/// Everything the widget shows for one render.
struct WidgetSnapshot {
    var groups: [WidgetGroups.Group]
    var cards: [[WidgetCardInfo]]
    var layout: WidgetLayout.Layout
    var cellHeight: Double

    @MainActor
    static func build(_ model: AppModel) -> WidgetSnapshot {
        let prefs = model.prefs
        let now = model.now
        let groups = model.widgetGroups()
        let cards = groups.map { g in g.items.map { WidgetCardInfo.make($0, now: now, prefs: prefs) } }
        let widest = cards.flatMap { $0 }.map(\.minWidth).max() ?? 0
        let minimumCell = max(94, max(prefs.titleSize * 6.5, widest)).rounded(.up)
        let preferredCell = max(minimumCell, max(112, max(prefs.titleSize * 7.5, prefs.remainingSize * 8.5))).rounded(.up)
        let cellHeight = WidgetMetrics.cellHeight(prefs)
        let area = WidgetPanelController.shared.availableArea()
        let horizontalChrome = 14.0
        let headerHeight = max(prefs.clockSize * 1.32, 24).rounded(.up)
        let chromeHeight = headerHeight + 8
        let previewIndex = groups.firstIndex(where: { $0.preview }) ?? -1
        let layout = WidgetLayout.chooseAdaptive(groups.map { $0.items.count }, preferredCell: preferredCell, minimumCell: minimumCell,
                                                 cellHeight: cellHeight, headerWidth: 0,
                                                 availableWidth: max(1, (area.width - horizontalChrome - 1).rounded(.down)),
                                                 availableHeight: max(0, area.height - chromeHeight - 2),
                                                 preferredWindowWidth: nil, previewGroup: previewIndex)
        return WidgetSnapshot(groups: groups, cards: cards, layout: layout, cellHeight: cellHeight)
    }
}

/// Root of the widget panel: WidgetBody (Canvas, Line border, radius 6 / 10 mini, padding 6,3).
struct WidgetRoot: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState

    var body: some View {
        content
            .fixedSize()
            .background(GeometryReader { g in
                Color.clear.preference(key: WidgetSizeKey.self, value: g.size)
            })
            .onPreferenceChange(WidgetSizeKey.self) { size in
                Task { @MainActor in
                    WidgetPanelController.shared.resize(size)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.colorScheme, model.theme == "dark" ? .dark : .light)
            .modifier(ActionPromptHost(active: !shell.managerVisible && !shell.dialogWindowOpen && dialogs.current == nil))
    }

    @ViewBuilder
    private var content: some View {
        if model.prefs.miniWidget {
            WidgetMiniBar()
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        } else {
            WidgetBody(snapshot: WidgetSnapshot.build(model))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
    }
}

struct WidgetBody: View {
    @EnvironmentObject var model: AppModel
    var snapshot: WidgetSnapshot

    private var showCards: Bool {
        !model.prefs.collapsed && !snapshot.groups.isEmpty && !snapshot.layout.bands.isEmpty
    }

    private var countText: String {
        if model.prefs.collapsed {
            let c = model.todayCounts()
            return "\(c.done)/\(c.total)"
        }
        return WidgetGroups.countText(snapshot.groups, hidden: snapshot.layout.hidden)
    }

    private var countTooltip: String {
        if model.prefs.collapsed || snapshot.groups.isEmpty { return "" }
        if snapshot.layout.bands.isEmpty {
            return "화면에 모든 항목을 표시할 수 없습니다. FOCUS에서 전체 일정을 열 수 있습니다."
        }
        if snapshot.layout.hidden > 0 {
            return "화면 크기 한계로 \(snapshot.layout.hidden)개는 전체 일정에서 확인할 수 있습니다."
        }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(countText: countText, countTooltip: countTooltip)
            if showCards {
                WidgetCardsView(snapshot: snapshot)
                    .padding(.top, 2)
                    .padding(.bottom, 1)
            }
        }
    }
}

/// Small header buttons (Windows widget buttons: font 11–15, width 23/24).
struct WidgetButtonStyle: ButtonStyle {
    var fill: Color = Theme.buttonSurface
    var ink: Color = Theme.ink
    var size: CGFloat = 11
    var width: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .ff(size)
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, width == nil ? 6 : 0)
            .frame(width: width, height: 24)
            .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Header row (§1.2): clock, date, count, buttons. Dragging moves the widget.
struct WidgetHeader: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    var countText: String
    var countTooltip: String

    private var collapsed: Bool { model.prefs.collapsed }

    private var recording: Bool {
        model.isStudying && !(model.focus?.onBreak ?? false)
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(Fmt.timeSeconds.string(from: model.now))
                .ff(CGFloat(model.prefs.clockSize), bold: true)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .fixedSize()
            if !collapsed {
                Text(Fmt.widgetDate.string(from: model.now))
                    .ff(12)
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, 6)
                    .fixedSize()
            }
            Spacer(minLength: 5)
            Text(countText)
                .ff(11)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .fixedSize()
                .help(countTooltip)
            Spacer(minLength: 5)
            buttons
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in WidgetPanelController.shared.dragChanged() }
                .onEnded { _ in WidgetPanelController.shared.dragEnded() }
        )
    }

    private var buttons: some View {
        HStack(spacing: 3) {
            if !collapsed {
                Button(model.prefs.todayOnly ? "오늘" : "전체") { model.toggleScope() }
                    .buttonStyle(WidgetButtonStyle())
                    .help("오늘 공부 + 예정 시험·과제·프로젝트 + 필요한 내일 미리보기 / 전체 일정")
            }
            Button(model.focusActive ? model.focusButtonText : "집중") { dialogs.open(.focusTimer) }
                .buttonStyle(WidgetButtonStyle(fill: recording ? Theme.burgundy : Theme.buttonSurface,
                                               ink: recording ? Theme.scheduleEndInk : Theme.ink, width: 78))
                .help("집중 타이머")
            moreMenu
            Button("⚙") { dialogs.open(.widgetSettings) }
                .buttonStyle(WidgetButtonStyle(size: 13, width: 24))
                .help("설정")
            Button("▁") { WidgetPanelController.shared.toggleMini() }
                .buttonStyle(WidgetButtonStyle(size: 12, width: 23))
                .help("초소형 위젯")
            Button(collapsed ? "⌄" : "⌃") { WidgetPanelController.shared.toggleFold() }
                .buttonStyle(WidgetButtonStyle(size: 13, width: 23))
                .help("접기 / 펼치기")
            if !collapsed {
                Button(model.theme == "dark" ? "☀" : "☾") { model.toggleTheme() }
                    .buttonStyle(WidgetButtonStyle(size: 12, width: 23))
                    .help(model.theme == "dark" ? "화이트 모드로 전환" : "다크 모드로 전환")
            }
            Button("FOCUS ↗") { shell.showManager() }
                .buttonStyle(WidgetButtonStyle(fill: Theme.accent, ink: Theme.accentInk))
            Button("×") { shell.quit() }
                .buttonStyle(WidgetButtonStyle(size: 15, width: 23))
                .help("프로그램 종료")
                .padding(.leading, 3)
        }
    }

    /// "⋯" menu (§1.7).
    private var moreMenu: some View {
        Menu {
            Button(model.todayClosed ? "오늘 결산 보기" : "오늘 공부 종료") {
                model.run { options in model.endStudy(options: options) }
            }
            Button("오늘 브리핑") { shell.navigate(.today) }
            Button("중요 일정") { dialogs.open(.urgent) }
            Button("월간 달력") { dialogs.open(.monthCalendar) }
            Button("완료 기록") { dialogs.open(.completionHistory) }
            if collapsed {
                Divider()
                Button("화이트 / 다크") { model.toggleTheme() }
                Button("오늘 / 전체 전환") { model.toggleScope() }
            }
        } label: {
            Text("⋯").ff(14).foregroundStyle(Theme.ink)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24, height: 24)
        .background(Theme.buttonSurface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .help("공부 종료 · 중요 일정 · 완료 기록 · 달력")
    }
}

/// 초소형 위젯 (§1.6): "오늘 할 일 d/t" or the timer, and "↗" to restore.
struct WidgetMiniBar: View {
    @EnvironmentObject var model: AppModel

    private var recording: Bool {
        model.isStudying && !(model.focus?.onBreak ?? false)
    }

    private var text: String {
        if model.focusActive { return model.focusButtonText }
        let c = model.todayCounts()
        return "오늘 할 일 \(c.done)/\(c.total)"
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(text)
                .ff(14, bold: true)
                .monospacedDigit()
                .foregroundStyle(recording ? Theme.errorInk : Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.trailing, 4)
            Button("↗") { WidgetPanelController.shared.toggleMini() }
                .buttonStyle(WidgetButtonStyle(size: 12, width: 20))
                .help("이전 위젯으로 복원")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in WidgetPanelController.shared.dragChanged() }
                .onEnded { _ in WidgetPanelController.shared.dragEnded() }
        )
    }
}

/// GroupsPanel: bands of sections, 3 px gaps, plus the "+N개 ↗" overflow button.
struct WidgetCardsView: View {
    var snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WidgetLayout.gap)) {
            ForEach(0..<snapshot.layout.bands.count, id: \.self) { b in
                WidgetBandView(snapshot: snapshot, band: snapshot.layout.bands[b])
            }
        }
        .frame(width: CGFloat(snapshot.layout.contentWidth), alignment: .leading)
    }
}

struct WidgetBandView: View {
    @EnvironmentObject var shell: ShellState
    var snapshot: WidgetSnapshot
    var band: WidgetLayout.Band

    var body: some View {
        HStack(alignment: .center, spacing: CGFloat(WidgetLayout.gap)) {
            ForEach(0..<band.sections.count, id: \.self) { i in
                sectionView(band.sections[i])
            }
        }
        .frame(height: CGFloat(band.height(snapshot.cellHeight)), alignment: .leading)
    }

    @ViewBuilder
    private func sectionView(_ section: WidgetLayout.Section) -> some View {
        if section.group < 0 {
            Button("+\(snapshot.layout.hidden)개 ↗") { shell.navigate(.schedule) }
                .buttonStyle(WidgetOverflowStyle(height: CGFloat(snapshot.cellHeight)))
                .help("화면 크기 한계 · 전체 일정 열기")
        } else {
            WidgetSectionView(group: snapshot.groups[section.group],
                              cards: slice(section),
                              columns: max(1, section.columns),
                              cellWidth: snapshot.layout.cellWidth,
                              cellHeight: snapshot.cellHeight,
                              width: section.width(snapshot.layout.cellWidth))
        }
    }

    private func slice(_ section: WidgetLayout.Section) -> [WidgetCardInfo] {
        let all = snapshot.cards[section.group]
        let start = min(section.start, all.count)
        let end = min(section.start + section.count, all.count)
        return Array(all[start..<end])
    }
}

struct WidgetOverflowStyle: ButtonStyle {
    var height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .ff(12)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 3)
            .frame(width: CGFloat(WidgetLayout.overflowWidth), height: height)
            .background(Theme.buttonSurface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// One group section: Card panel (radius 4, padding 2), label 11 SemiBold (width 32), card grid.
struct WidgetSectionView: View {
    var group: WidgetGroups.Group
    var cards: [WidgetCardInfo]
    var columns: Int
    var cellWidth: Double
    var cellHeight: Double
    var width: Double

    private var labelColor: Color {
        group.preview ? Theme.muted : WidgetMetrics.kindInk(group.kind)
    }

    private var rowCount: Int {
        (cards.count + columns - 1) / columns
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(group.label)
                .ff(11, bold: true)
                .foregroundStyle(labelColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: CGFloat(WidgetLayout.labelWidth))
                .padding(.trailing, CGFloat(WidgetLayout.gap))
            grid
        }
        .padding(3)
        .frame(width: CGFloat(width), alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: CGFloat(WidgetLayout.gap)) {
            ForEach(0..<rowCount, id: \.self) { r in
                HStack(spacing: CGFloat(WidgetLayout.gap)) {
                    ForEach(0..<columns, id: \.self) { c in
                        cell(r * columns + c)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ index: Int) -> some View {
        if index < cards.count {
            WidgetCardView(info: cards[index])
                .frame(width: CGFloat(cellWidth), height: CGFloat(cellHeight))
        }
    }
}

/// Compact card (§1.4): CategoryRow (radius 2, padding 3,2,4,2), title line, D-day + percent.
struct WidgetCardView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var info: WidgetCardInfo

    private var titleSize: CGFloat { CGFloat(model.prefs.titleSize) }
    private var metricSize: CGFloat { CGFloat(max(12, model.prefs.remainingSize)) }

    private var days: Int {
        model.now.daysUntil(info.due)
    }

    private var ddayColor: Color {
        if info.kind == TaskKinds.study || info.kind == TaskKinds.life {
            return days < 0 ? Theme.errorInk : Theme.ink
        }
        return WidgetMetrics.color(TaskItem.urgencyColorKey(Double(days)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            titleLine
            HStack(spacing: 0) {
                Text(StudyTime.dday(info.due, model.now))
                    .ff(metricSize, bold: true)
                    .foregroundStyle(ddayColor)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text("\(info.percent)%")
                    .ff(metricSize, bold: true)
                    .foregroundStyle(WidgetMetrics.kindInk(info.kind))
                    .lineLimit(1)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(WidgetMetrics.kindSection(info.kind))
        .overlay(alignment: .leading) {
            Rectangle().fill(WidgetMetrics.kindInk(info.kind)).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .contentShape(Rectangle())
        .help(info.tooltip)
        .onTapGesture(count: 2) { edit() }
        .contextMenu { menu }
    }

    @ViewBuilder
    private var titleLine: some View {
        if let secondary = info.secondary {
            HStack(spacing: 0) {
                Text(info.title)
                    .ff(titleSize, bold: true)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                Text(" - ")
                    .ff(titleSize)
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                Text(secondary)
                    .ff(titleSize, bold: true)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1.2)
            }
        } else {
            Text(info.title)
                .ff(titleSize, bold: true)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    /// Double-click: plan → Progress of that step; task → Details when completed, otherwise Progress.
    private func edit() {
        if let plan = info.plan {
            if plan.closedGoal == nil, let step = plan.step, !plan.task.isCompleted {
                dialogs.open(.progress(taskId: plan.task.id, stepId: step.id))
            }
            return
        }
        let task = info.task
        if task.isCompleted {
            dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: false))
        } else {
            dialogs.open(.progress(taskId: task.id, stepId: nil))
        }
    }

    private var completionTitle: String {
        let task = info.task
        if task.isCompleted { return "완료 취소" }
        switch task.effectiveKind {
        case TaskKinds.exam: return "시험 응시 완료"
        case TaskKinds.assignment: return "과제 제출 완료"
        case TaskKinds.project: return "프로젝트 완료"
        default: return "완료 처리"
        }
    }

    @ViewBuilder
    private var menu: some View {
        if let plan = info.plan {
            if plan.closedGoal == nil, let step = plan.step, !plan.task.isCompleted {
                Button("진행률 / 남은 공부 날짜") {
                    dialogs.open(.progress(taskId: plan.task.id, stepId: step.id))
                }
                Button(plan.checked ? "완료 취소" : "완료 처리") {
                    let taskId = plan.task.id
                    let stepId = step.id
                    let done = !plan.checked
                    model.run { options in model.setStepCompleted(taskId, stepId, done, options: options) }
                }
            }
        } else {
            taskMenu
        }
    }

    @ViewBuilder
    private var taskMenu: some View {
        let task = info.task
        Button("진행률 / 남은 작업 날짜") {
            dialogs.open(.progress(taskId: task.id, stepId: nil))
        }
        .disabled(task.isCompleted)
        Button(task.effectiveKind == TaskKinds.study ? "상세 수정" : "세부계획") {
            dialogs.open(.details(request: EditRequest(task: task, isNew: false), focusPlans: task.effectiveKind != TaskKinds.study))
        }
        Button(completionTitle) {
            let taskId = task.id
            let done = !task.isCompleted
            model.run { options in model.setCompleted(taskId, done, options: options) }
        }
    }
}

// MARK: - Menu bar extra

/// Sets the hosting NSWindow level (SwiftUI on macOS 14 has no window-level modifier).
struct WindowLevelSetter: NSViewRepresentable {
    var floating: Bool
    var movable = false
    var allSpaces = true

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            apply(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        Task { @MainActor in
            apply(nsView.window)
        }
    }

    private func apply(_ window: NSWindow?) {
        guard let window else { return }
        window.level = floating ? .floating : .normal
        if allSpaces {
            window.collectionBehavior.insert(.canJoinAllSpaces)
        }
        window.isMovableByWindowBackground = movable
    }
}

import SwiftUI
import AppKit
import FocusCore

// Program dialogs opened from 설정 and the widget: 위젯 설정, 자동 백업 / 복원,
// 개인화 데이터, 특수 이벤트, 학기 · 방학 관리 (Windows ExtraWindows.Settings.cs,
// PersonalizationView.cs, AcademicProfileView.cs).

// MARK: - Small shared controls (shell area)

/// Windows CheckBox: 15×15 box, Field fill, HoverLine border; checked = Accent with AccentInk tick.
struct ShellCheckBox: View {
    var title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(alignment: .center, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isOn ? Theme.accent : Theme.field)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(isOn ? Theme.accent : Theme.hoverLine, lineWidth: 1)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.accentInk)
                    }
                }
                .frame(width: 17, height: 17)
                Text(title)
                    .ff(15)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "선택됨" : "선택 안 됨")
    }
}

/// Full-width dialog button (ExtraWindows.Button in a vertical StackPanel, margin top 8).
struct ShellWideButton: View {
    var title: String
    var role: FocusButtonRole
    var action: () -> Void

    init(_ title: String, role: FocusButtonRole = .normal, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .focusButton(role)
        .padding(.top, 4)
    }
}

/// Bordered card used by list dialogs (Ui.Panel "Card").
struct ShellPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75).allowsHitTesting(false))
    }
}

enum ShellPaging {
    static func pages(_ count: Int, _ size: Int) -> Int {
        max(1, (count + size - 1) / size)
    }

    static func slice<T>(_ items: [T], page: Int, size: Int) -> [T] {
        let current = min(max(0, page), pages(items.count, size) - 1)
        return Array(items.dropFirst(current * size).prefix(size))
    }

    /// Fixed Windows dialog height, clamped to the screen.
    static func height(_ value: CGFloat) -> CGFloat {
        min(value, max(300, ShellMetrics.work.height - 60))
    }
}

// MARK: - 위젯 설정 (§3.2, 390×745)

struct WidgetSettingsDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var themeIndex = 0
    @State private var opacity = 1.0
    @State private var alerts = true
    @State private var hideFullscreen = true
    @State private var titleSize = 14.0
    @State private var clockSize = 18.0
    @State private var remainingSize = 13.0
    @State private var focus = ""
    @State private var rest = ""
    @State private var status = ""
    @State private var loaded = false

    private static let themeOptions = ["수동 전환", "macOS 설정에 맞춤", "시간대 (07:00~19:00 라이트)"]

    var body: some View {
        DialogFrame("위젯 설정", width: 390) {
            themeSection
            checkSection
            sizeSection
            minuteSection
            if !status.isEmpty {
                Text(status).ff(12).foregroundStyle(Theme.errorInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ShellWideButton("적용", role: .primary) { save(reset: false) }
                .keyboardShortcut(.defaultAction)
            ShellWideButton("위젯 크기 초기화 후 적용") { save(reset: true) }
            ShellWideButton("데이터 백업 / 복원") { dialogs.open(.backup) }
        }
        .frame(height: ShellPaging.height(745))
        .onAppear(perform: load)
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            FormField("테마 자동 전환") {
                Picker("", selection: $themeIndex) {
                    ForEach(0..<WidgetSettingsDialog.themeOptions.count, id: \.self) { i in
                        Text(WidgetSettingsDialog.themeOptions[i]).tag(i)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.large)
            }
            Text("불투명도 \(Int((opacity * 100).rounded()))%").ff(13).foregroundStyle(Theme.muted)
            Slider(value: $opacity, in: 0.55...1, step: 0.05)
        }
    }

    private var checkSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShellCheckBox(title: "마감 1시간 / 10분 전 및 기한 알림", isOn: $alerts)
                .padding(.top, 12)
                .padding(.bottom, 4)
            ShellCheckBox(title: "전체 화면 앱 사용 중 위젯 숨기기", isOn: $hideFullscreen)
                .padding(.top, 8)
                .padding(.bottom, 4)
        }
    }

    private var sizeSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sizeSlider("제목 글자 크기", value: $titleSize, range: 12...24)
            sizeSlider("시계 글자 크기", value: $clockSize, range: 14...28)
            sizeSlider("남은 시간 글자 크기", value: $remainingSize, range: 11...24)
        }
    }

    private var minuteSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormField("집중 시간 (분)") {
                FocusTextField(placeholder: "25", text: $focus)
            }
            FormField("휴식 시간 (분)") {
                FocusTextField(placeholder: "5", text: $rest)
            }
        }
        .padding(.top, 6)
    }

    private func sizeSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(label) \(Int(value.wrappedValue.rounded()))").ff(13).foregroundStyle(Theme.muted)
            Slider(value: value, in: range, step: 1)
        }
        .padding(.top, 7)
    }

    private func load() {
        if loaded { return }
        loaded = true
        let p = model.prefs
        themeIndex = p.themeMode == "system" ? 1 : (p.themeMode == "time" ? 2 : 0)
        opacity = p.opacity
        alerts = p.alerts
        hideFullscreen = p.hideFullscreen
        titleSize = p.titleSize
        clockSize = p.clockSize
        remainingSize = p.remainingSize
        focus = String(p.focusMinutes)
        rest = String(p.breakMinutes)
    }

    /// 적용 / 위젯 크기 초기화 후 적용. Closing without 적용 discards the changes.
    private func save(reset: Bool) {
        guard let f = Int(focus.trimmingCharacters(in: .whitespaces)), f >= 1, f <= 120,
              let r = Int(rest.trimmingCharacters(in: .whitespaces)), r >= 1, r <= 60 else {
            status = "집중 1~120분, 휴식 1~60분으로 입력하세요."
            return
        }
        let old = model.prefs
        var p = model.prefs
        p.opacity = opacity
        p.alerts = alerts
        p.hideFullscreen = hideFullscreen
        p.titleSize = titleSize.rounded()
        p.clockSize = clockSize.rounded()
        p.remainingSize = remainingSize.rounded()
        p.themeMode = themeIndex == 1 ? "system" : (themeIndex == 2 ? "time" : "manual")
        p.focusMinutes = f
        p.breakMinutes = r
        if reset {
            p.customSize = false
            p.widgetWidth = 680
            p.widgetHeight = 210
            p.collapsed = false
            p.miniWidget = false
        }
        model.prefs = p
        if let error = model.savePrefsQuietly() {
            model.prefs = old
            status = error
            return
        }
        model.autoTheme()
        if reset {
            WidgetPanelController.shared.resetPlacement()
        }
        dialogs.close()
    }
}

// MARK: - 자동 백업 / 복원 (§3.2a, 480×480)

struct BackupDialog: View {
    @EnvironmentObject var model: AppModel
    @State private var files: [URL] = []
    @State private var selected: Int?
    @State private var status = ""
    @State private var confirmRestore = false
    @State private var restartMessage: String?
    @State private var loaded = false

    private var restartBinding: Binding<Bool> {
        Binding(get: { restartMessage != nil }, set: { shown in
            if !shown { restartMessage = nil }
        })
    }

    var body: some View {
        DialogFrame("자동 백업 / 복원", width: 480) {
            Text("자동 전체 백업 7일 · 일정 백업 30개. 전체 복원은 앱 재실행 시 적용됩니다.")
                .ff(14)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            backupList
                .padding(.top, 8)
            if !status.isEmpty {
                Text(status).ff(12).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ShellWideButton("지금 백업") {
                status = model.backupNow() ?? "백업 완료"
                refresh()
            }
            ShellWideButton("선택 버전 복원", role: .primary) {
                if selected == nil {
                    status = "복원할 버전을 선택하세요."
                } else {
                    confirmRestore = true
                }
            }
        }
        .frame(height: ShellPaging.height(480))
        .alert("백업 복원", isPresented: $confirmRestore) {
            Button("예") { restore() }
            Button("아니요", role: .cancel) {}
        } message: {
            Text("선택한 버전으로 복원할까요? 전체 백업은 설정과 집중 기록도 복원하며 현재 데이터의 안전 백업을 먼저 만듭니다.")
        }
        .alert("자동 백업 / 복원", isPresented: restartBinding) {
            Button("확인") { NSApp.terminate(nil) }
        } message: {
            Text(restartMessage ?? "")
        }
        .onAppear {
            if !loaded {
                loaded = true
                status = model.backupStatus
                refresh()
            }
        }
    }

    private var backupList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<files.count, id: \.self) { i in
                    row(i)
                }
            }
        }
        .frame(height: 230)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func row(_ i: Int) -> some View {
        Text(label(files[i]))
            .ff(14)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected == i ? Theme.selected : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture { selected = i }
    }

    private func isFull(_ url: URL) -> Bool {
        url.path.contains("/full-backups/") || url.pathExtension.lowercased() == "zip"
    }

    private func label(_ url: URL) -> String {
        if isFull(url) {
            return "전체 · " + url.lastPathComponent
        }
        return "일정 · " + url.deletingPathExtension().lastPathComponent
    }

    private func refresh() {
        files = model.backups()
        if let s = selected, s >= files.count {
            selected = nil
        }
    }

    private func restore() {
        guard let i = selected, i < files.count else { return }
        let url = files[i]
        let full = isFull(url)
        let error = model.restoreBackup(url)
        status = error ?? "복원 완료"
        refresh()
        if full, let message = error, message.hasPrefix("전체 복원 준비 완료") {
            // Windows shows the message and then shuts the app down.
            restartMessage = message
        }
    }
}

// MARK: - 개인화 데이터 (§3.22, 560×680)

struct PersonalizationDialog: View {
    @EnvironmentObject var model: AppModel
    @State private var status = ""
    @State private var learnedPage = 0
    @State private var entryPage = 0
    @State private var confirmReset = false

    private var enabledBinding: Binding<Bool> {
        Binding(get: { model.prefs.personalizationEnabled }, set: { value in
            let old = model.prefs.personalizationEnabled
            model.prefs.personalizationEnabled = value
            if let error = model.savePrefsQuietly() {
                model.prefs.personalizationEnabled = old
                status = error
            }
        })
    }

    var body: some View {
        DialogFrame("개인화 데이터", width: 560) {
            ShellCheckBox(title: "일정 입력 기억 및 예상시간 추천", isOn: enabledBinding)
            if !status.isEmpty {
                Text(status).ff(12).foregroundStyle(Theme.errorInk)
            }
            ShellWideButton("제외한 추천 다시 표시") {
                saveExclusions([], reset: model.prefs.personalizationResetAt)
            }
            ShellWideButton("개인화 기억 초기화") { confirmReset = true }
            learnedSection
            entrySection
        }
        .frame(height: ShellPaging.height(680))
        .alert("초기화", isPresented: $confirmReset) {
            Button("예") { saveExclusions([], reset: Date()) }
            Button("아니요", role: .cancel) {}
        } message: {
            Text("추천 기억만 초기화합니다. 공부기록은 유지되며 시간 학습은 다음 공부일부터 다시 시작합니다.")
        }
    }

    private var learnedSection: some View {
        let learned = model.personalizationEstimates()
        let slice = ShellPaging.slice(learned, page: learnedPage, size: 8)
        return VStack(alignment: .leading, spacing: 4) {
            Text("예상시간 학습").ff(17, bold: true).foregroundStyle(Theme.ink)
            ForEach(0..<slice.count, id: \.self) { i in
                excludeRow(estimateText(slice[i]), key: slice[i].key)
            }
            Pager(page: $learnedPage, pages: ShellPaging.pages(learned.count, 8), count: learned.count)
            if learned.isEmpty {
                Text("아직 직접 입력한 완료 기록이 부족해요.").ff(12).foregroundStyle(Theme.muted)
            }
        }
        .padding(.top, 10)
    }

    private var entrySection: some View {
        let entries = model.personalizationEntries()
        let slice = ShellPaging.slice(entries, page: entryPage, size: 8)
        return VStack(alignment: .leading, spacing: 4) {
            Text("등록 기억").ff(17, bold: true).foregroundStyle(Theme.ink)
            ForEach(0..<slice.count, id: \.self) { i in
                excludeRow("\(slice[i].title) · \(slice[i].subject) · \(slice[i].uses)회", key: slice[i].key)
            }
            Pager(page: $entryPage, pages: ShellPaging.pages(entries.count, 8), count: entries.count)
            if entries.isEmpty {
                Text("등록된 입력 기억 없음").ff(12).foregroundStyle(Theme.muted)
            }
        }
        .padding(.top, 10)
    }

    private func estimateText(_ item: Personalization.Estimate) -> String {
        let advice = item.count >= 3 ? "추천 \(item.minutes)분" : "학습 중"
        return "\(item.subject) · \(item.type) · \(item.count)건\n\(advice) · 실제 \(WorkloadPlan.duration(item.actual)) / 계획 \(WorkloadPlan.duration(item.expected))"
    }

    private func excludeRow(_ text: String, key: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(text)
                .ff(13)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("제외") { exclude(key) }
                .focusButton(compact: true)
        }
        .padding(.vertical, 2)
    }

    private func exclude(_ key: String) {
        var values = model.prefs.personalizationExcluded
        if !values.contains(key) { values.append(key) }
        saveExclusions(values, reset: model.prefs.personalizationResetAt)
    }

    private func saveExclusions(_ values: [String], reset: Date?) {
        let previous = model.prefs.personalizationExcluded
        let when = model.prefs.personalizationResetAt
        model.prefs.personalizationExcluded = values
        model.prefs.personalizationResetAt = reset
        if let error = model.savePrefsQuietly() {
            model.prefs.personalizationExcluded = previous
            model.prefs.personalizationResetAt = when
            status = error
        }
    }
}

// MARK: - 특수 이벤트 (manager §9, 550×650)

struct EventsDialog: View {
    enum Mode {
        case list, edit, conflict
    }

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    @State private var mode = Mode.list
    @State private var page = 0
    @State private var status = ""
    @State private var deleteTarget: AcademicEvent?
    // Editor ("이벤트 설정")
    @State private var editing: AcademicEvent?
    @State private var title = "여행"
    @State private var from = Date().startOfDay
    @State private var until = Date().startOfDay
    @State private var allDay = true
    @State private var block = true
    @State private var start: Int? = 540
    @State private var end: Int? = 1080
    @State private var editError = ""
    // Conflict preview ("이벤트와 겹치는 일정")
    @State private var pending: [AcademicEvent] = []
    @State private var conflicts: [ScheduleConflicts.Conflict] = []
    @State private var conflictPage = 0

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil }, set: { shown in
            if !shown { deleteTarget = nil }
        })
    }

    var body: some View {
        Group {
            switch mode {
            case .list: listView
            case .edit: editView
            case .conflict: conflictView
            }
        }
        .alert("삭제", isPresented: deleteBinding) {
            Button("예") {
                if let target = deleteTarget {
                    save(model.prefs.academicEvents.filter { $0.id != target.id })
                }
            }
            Button("아니요", role: .cancel) {}
        } message: {
            Text("이벤트와 해당 공부불가시간을 제거할까요?")
        }
    }

    // MARK: List

    private var sortedEvents: [AcademicEvent] {
        model.prefs.academicEvents.sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }
    }

    private var listView: some View {
        let events = sortedEvents
        let slice = ShellPaging.slice(events, page: page, size: 8)
        return DialogFrame("특수 이벤트", width: 550) {
            ForEach(slice) { e in
                eventCard(e)
            }
            Pager(page: $page, pages: ShellPaging.pages(events.count, 8), count: events.count)
            if events.isEmpty {
                Text("등록한 이벤트가 없어요.").ff(13).foregroundStyle(Theme.muted)
            }
            if !status.isEmpty {
                Text(status).ff(12).foregroundStyle(Theme.errorInk)
            }
            ShellWideButton("+ 특수 이벤트 추가", role: .primary) { beginEdit(nil) }
            ShellWideButton("주간 시간표에서 재배치") {
                dialogs.close()
                shell.navigate(.timetable)
            }
        }
        .frame(height: ShellPaging.height(650))
    }

    private func rangeText(_ e: AcademicEvent) -> String {
        let s = e.start ?? Date()
        let rawEnd = e.end ?? s
        let shownEnd = e.allDay ? rawEnd.addingMinutes(-1) : rawEnd
        let kind = e.blockStudy ? "공부 불가" : "일정 정보"
        return Fmt.monthDayTime.string(from: s) + "–" + Fmt.monthDayTime.string(from: shownEnd) + " · " + kind
    }

    private func eventCard(_ e: AcademicEvent) -> some View {
        ShellPanel {
            Text(e.title).ff(16, bold: true).foregroundStyle(Theme.ink)
            Text(rangeText(e)).ff(12).foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                Button("수정") { beginEdit(e) }
                    .focusButton(compact: true)
                Button("삭제") { deleteTarget = e }
                    .focusButton(.danger, compact: true)
            }
        }
    }

    // MARK: Editor

    private func beginEdit(_ prior: AcademicEvent?) {
        let today = Date().startOfDay
        editing = prior
        title = prior?.title ?? "여행"
        from = prior?.start?.startOfDay ?? today
        if let prior, let e = prior.end {
            until = prior.allDay ? e.addingDays(-1).startOfDay : e.startOfDay
        } else {
            until = today
        }
        allDay = prior?.allDay ?? true
        block = prior?.blockStudy ?? true
        start = prior?.start.map { Int($0.timeOfDayMinutes) } ?? 540
        end = prior?.end.map { Int($0.timeOfDayMinutes) } ?? 1080
        editError = ""
        mode = .edit
    }

    private var editView: some View {
        DialogFrame("이벤트 설정", width: 460) {
            FormField("이벤트 이름 (여행, 워홀, 인턴십 등)") {
                FocusTextField(placeholder: "여행", text: $title)
            }
            FormField("시작 날짜") {
                DateInput(date: requiredDate($from))
            }
            FormField("종료 날짜 (포함)") {
                DateInput(date: requiredDate($until))
            }
            ShellCheckBox(title: "종일", isOn: $allDay)
            ShellCheckBox(title: "공부불가시간으로 처리", isOn: $block)
                .padding(.top, 6)
            if !allDay {
                clockFields
            }
            StatusText(text: editError)
            ShellWideButton("확인", role: .primary) { confirmEdit() }
                .keyboardShortcut(.defaultAction)
            ShellWideButton("취소") { mode = .list }
        }
    }

    private var clockFields: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormField("시작 시각") {
                TimeInput(minutes: $start)
            }
            FormField("종료 시각") {
                TimeInput(minutes: $end)
            }
        }
        .padding(.top, 6)
    }

    private func confirmEdit() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || until.startOfDay < from.startOfDay {
            editError = "이름과 날짜를 확인하세요."
            return
        }
        var begin = from.startOfDay
        var finish = until.startOfDay.addingDays(1)
        if !allDay {
            guard let a = start, let b = end else {
                editError = "시각을 확인하세요."
                return
            }
            begin = from.startOfDay.addingMinutes(a)
            finish = until.startOfDay.addingMinutes(b)
        }
        if finish <= begin {
            editError = "종료 시각은 시작 이후여야 합니다."
            return
        }
        let result = AcademicEvent(id: editing?.id ?? newId(), title: name, start: begin, end: finish, blockStudy: block, allDay: allDay)
        let next = model.prefs.academicEvents.filter { $0.id != result.id } + [result]
        save(next)
    }

    // MARK: Save with conflict preview

    private func save(_ next: [AcademicEvent]) {
        let newBlocks = model.prefs.unavailableBlocks + next.flatMap { $0.blocks() }
        let liveKey = model.focus?.taskId.map { ScheduleConflicts.key($0, model.focus?.stepId) }
        let found = ScheduleConflicts.newConflicts(model.activeTasks, model.activeTasks, model.prefs.effectiveBlocks, newBlocks,
                                                   now: Date(), liveEnd: model.focusReservedUntil, liveKey: liveKey)
        if !found.isEmpty {
            pending = next
            conflicts = found
            conflictPage = 0
            mode = .conflict
            return
        }
        commit(next)
    }

    private func commit(_ next: [AcademicEvent]) {
        let result = model.saveAcademicEvents(next, options: ActionOptions(confirmed: [.conflicts]))
        if case .failed(let message) = result {
            status = message
        } else {
            status = ""
        }
        mode = .list
    }

    private var conflictDays: [Date] {
        Array(Set(conflicts.map { $0.start.startOfDay })).sorted()
    }

    private var conflictView: some View {
        let keys = Set(conflicts.map { $0.left.key })
        let days = conflictDays
        let slice = ShellPaging.slice(days, page: conflictPage, size: 2)
        return DialogFrame("이벤트와 겹치는 일정", width: 650) {
            Text("공부 계획 \(keys.count)개와 겹칩니다.").ff(17, bold: true).foregroundStyle(Theme.errorInk)
            ForEach(slice, id: \.self) { day in
                conflictDay(day)
            }
            Pager(page: $conflictPage, pages: ShellPaging.pages(days.count, 2), count: days.count)
            Text("이벤트만 저장하고 공부 계획은 그대로 둡니다. 주간 시간표에서 직접 옮길 수 있어요.")
                .ff(13)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ShellWideButton("이벤트 저장", role: .primary) { commit(pending) }
            ShellWideButton("취소") { mode = .list }
        }
        .frame(height: ShellPaging.height(600))
    }

    private func conflictDay(_ day: Date) -> some View {
        let items = conflicts.filter { $0.start.startOfDay == day }
        return ShellPanel {
            Text(Fmt.md.string(from: day) + " 변경 후 · 겹침").ff(14, bold: true).foregroundStyle(Theme.ink)
            ForEach(0..<items.count, id: \.self) { i in
                Text("\(items[i].left.title) ↔ \(items[i].right.title) · \(Fmt.time.string(from: items[i].start))–\(Fmt.time.string(from: items[i].end))")
                    .ff(13)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 학기 · 방학 관리 (manager §9, 590×690)

/// Data for the "학기별 공부 기록" page.
struct TermHistoryData {
    var names: [String]
    var groupNames: [String]
    var groupMinutes: [Int]
    var tasks: [TaskItem]
}

struct PeriodsDialog: View {
    enum Mode {
        case list, edit, goals, history, assign
    }

    @EnvironmentObject var model: AppModel
    @State private var mode = Mode.list
    @State private var status = ""
    // Editor
    @State private var editingPeriod: AcademicPeriod?
    @State private var editVacation = false
    @State private var periodTitle = ""
    @State private var periodStart = Date().startOfDay
    @State private var periodEnd = Date().startOfDay
    @State private var periodSubjects = ""
    @State private var periodActive = true
    @State private var editError = ""
    // 기간별 목표
    @State private var goalsPeriod: AcademicPeriod?
    @State private var goalSubjects: [String] = []
    @State private var goalTexts: [String: String] = [:]
    @State private var goalsError = ""
    // 학기별 공부 기록
    @State private var historyIndex = 0
    @State private var historySubject = ""
    @State private var historyPage = 0
    // 학기 지정
    @State private var assignTask: TaskItem?
    @State private var assignIndex = 0
    @State private var assignError = ""

    var body: some View {
        switch mode {
        case .list: listView
        case .edit: editView
        case .goals: goalsView
        case .history: historyView
        case .assign: assignView
        }
    }

    private var sortedPeriods: [AcademicPeriod] {
        model.prefs.academicPeriods.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    // MARK: List

    private var listView: some View {
        let periods = sortedPeriods
        return DialogFrame("학기 · 방학 관리", width: 590) {
            ForEach(periods) { p in
                periodCard(p)
            }
            if periods.isEmpty {
                Text("아직 등록한 학기·방학이 없어요.").ff(13).foregroundStyle(Theme.muted)
            }
            if !status.isEmpty {
                Text(status).ff(12).foregroundStyle(Theme.errorInk)
            }
            HStack(spacing: 6) {
                Button("+ 학기 추가") { beginEdit(nil, vacation: false) }
                    .focusButton(.primary)
                Button("+ 방학 추가") { beginEdit(nil, vacation: true) }
                    .focusButton()
            }
            .padding(.top, 4)
            ShellWideButton("기존 미지정 기록 보기") { openHistory(termId: nil, unassigned: true) }
        }
        .frame(height: ShellPaging.height(690))
    }

    private func periodHeading(_ p: AcademicPeriod) -> String {
        var text = p.title
        if model.prefs.activeTermId == p.id { text += " · 현재 학기" }
        if p.vacation { text += " · 방학" }
        return text
    }

    private func periodRange(_ p: AcademicPeriod) -> String {
        let a = p.start.map { Fmt.ymd.string(from: $0) } ?? ""
        let z = p.end.map { Fmt.ymd.string(from: $0) } ?? ""
        return "\(a)–\(z) · 과목 \(p.subjects.count)개"
    }

    private func periodCard(_ p: AcademicPeriod) -> some View {
        ShellPanel {
            Text(periodHeading(p)).ff(16, bold: true).foregroundStyle(Theme.ink)
            Text(periodRange(p)).ff(12).foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                Button("수정") { beginEdit(p, vacation: p.vacation) }
                    .focusButton(compact: true)
                if !p.vacation {
                    Button("현재 학기로") { makeCurrent(p) }
                        .focusButton(compact: true)
                }
                Button("기간별 목표") { beginGoals(p) }
                    .focusButton(compact: true)
                Button("기록 보기") { openHistory(termId: p.id, unassigned: false) }
                    .focusButton(compact: true)
            }
        }
    }

    private func makeCurrent(_ p: AcademicPeriod) {
        status = model.saveAcademicPeriods(model.prefs.academicPeriods, activeTermId: p.id) ?? ""
    }

    // MARK: Editor ("학기 설정" / "방학 설정", 480)

    private func beginEdit(_ period: AcademicPeriod?, vacation: Bool) {
        let today = Date().startOfDay
        let year = DotNetDate.calendar.component(.year, from: today)
        editingPeriod = period
        editVacation = vacation
        periodTitle = period?.title ?? (vacation ? "방학" : "\(year)년 학기")
        periodStart = period?.start ?? today
        let defaultEnd = DotNetDate.calendar.date(byAdding: .month, value: vacation ? 2 : 4, to: today) ?? today
        periodEnd = period?.end ?? defaultEnd
        periodSubjects = (period?.subjects ?? []).joined(separator: "\n")
        periodActive = !vacation && (period == nil || model.prefs.activeTermId == period?.id)
        editError = ""
        mode = .edit
    }

    private var editView: some View {
        DialogFrame(editVacation ? "방학 설정" : "학기 설정", width: 480) {
            FormField("이름") {
                FocusTextField(placeholder: "", text: $periodTitle)
            }
            FormField("시작일") {
                DateInput(date: requiredDate($periodStart))
            }
            FormField("종료일 (포함)") {
                DateInput(date: requiredDate($periodEnd))
            }
            FormField("과목 (한 줄에 한 과목)") {
                subjectsEditor
            }
            ShellWideButton("현재 과목 목록 가져오기") {
                periodSubjects = model.subjects.joined(separator: "\n")
            }
            if !editVacation {
                ShellCheckBox(title: "현재 학기로 선택", isOn: $periodActive)
                    .padding(.top, 6)
            }
            StatusText(text: editError)
            ShellWideButton("저장", role: .primary) { saveEdit() }
            ShellWideButton("취소") { mode = .list }
        }
    }

    private var subjectsEditor: some View {
        TextEditor(text: $periodSubjects)
            .ff(15)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: 80, maxHeight: 160)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func parsedSubjects() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in periodSubjects.components(separatedBy: CharacterSet.newlines) {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            let key = s.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(s)
        }
        return result
    }

    private func overlaps(_ a: Date, _ z: Date) -> Bool {
        model.prefs.academicPeriods.contains { t in
            guard t.id != editingPeriod?.id, t.vacation == editVacation, let s = t.start, let e = t.end else { return false }
            return s.startOfDay <= z && e.startOfDay >= a
        }
    }

    private func saveEdit() {
        let name = periodTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = periodStart.startOfDay
        let z = periodEnd.startOfDay
        if name.isEmpty || a > z {
            editError = "이름과 날짜를 확인하세요."
            return
        }
        if overlaps(a, z) {
            editError = "같은 종류의 다른 기간과 날짜가 겹칩니다."
            return
        }
        let periods = model.prefs.academicPeriods
        let goals = editingPeriod?.goals ?? (periods.isEmpty ? model.prefs.subjectGoals : [:])
        let draft = AcademicPeriod(id: editingPeriod?.id ?? newId(), title: name, start: a, end: z,
                                   vacation: editVacation, subjects: parsedSubjects(), goals: goals)
        let next = periods.filter { $0.id != draft.id } + [draft]
        let active = (!editVacation && periodActive) ? draft.id : model.prefs.activeTermId
        if let error = model.saveAcademicPeriods(next, activeTermId: active) {
            editError = error
            return
        }
        mode = .list
    }

    // MARK: 기간별 목표 ("{title} · 공부목표", 440)

    private func beginGoals(_ p: AcademicPeriod) {
        goalsPeriod = p
        var seen = Set<String>()
        var names: [String] = []
        for s in p.subjects + p.goals.keys.sorted() {
            let key = s.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            names.append(s)
        }
        goalSubjects = names
        var texts: [String: String] = [:]
        for s in names {
            texts[s] = String(p.goals[s] ?? 0)
        }
        goalTexts = texts
        goalsError = ""
        mode = .goals
    }

    private func goalBinding(_ subject: String) -> Binding<String> {
        Binding(get: { goalTexts[subject] ?? "0" }, set: { goalTexts[subject] = $0 })
    }

    private var goalsView: some View {
        DialogFrame((goalsPeriod?.title ?? "") + " · 공부목표", width: 440) {
            ForEach(goalSubjects, id: \.self) { s in
                FormField("\(s) (일일 분)") {
                    FocusTextField(placeholder: "0", text: goalBinding(s))
                }
            }
            if goalSubjects.isEmpty {
                Text("학기·방학 설정에서 과목을 등록하세요.").ff(14).foregroundStyle(Theme.ink)
            }
            StatusText(text: goalsError)
            ShellWideButton("저장", role: .primary) { saveGoals() }
            ShellWideButton("취소") { mode = .list }
        }
    }

    private func saveGoals() {
        guard let period = goalsPeriod else { return }
        var next: [String: Int] = [:]
        for s in goalSubjects {
            guard let n = Int((goalTexts[s] ?? "").trimmingCharacters(in: .whitespaces)), n >= 0, n <= 1440 else {
                goalsError = "0~1440분으로 입력하세요."
                return
            }
            if n > 0 { next[s] = n }
        }
        var periods = model.prefs.academicPeriods
        guard let i = periods.firstIndex(where: { $0.id == period.id }) else {
            mode = .list
            return
        }
        periods[i].goals = next
        if let error = model.saveAcademicPeriods(periods, activeTermId: model.prefs.activeTermId) {
            goalsError = error
            return
        }
        mode = .list
    }

    // MARK: 학기별 공부 기록 (550)

    private func openHistory(termId: String?, unassigned: Bool) {
        if let termId {
            let index = sortedPeriods.firstIndex(where: { $0.id == termId }) ?? -1
            historyIndex = max(0, index + 2)
        } else {
            historyIndex = unassigned ? 1 : 0
        }
        historySubject = ""
        historyPage = 0
        mode = .history
    }

    private var historyOptions: [String] {
        ["전체 학기", "미지정 학기"] + sortedPeriods.map(\.title)
    }

    private func historyData() -> TermHistoryData {
        let terms = sortedPeriods
        let i = historyIndex
        let term: AcademicPeriod? = (i >= 2 && i - 2 < terms.count) ? terms[i - 2] : nil
        let tasks = model.tasks.filter { t in
            guard t.countsAsStudy else { return false }
            if i == 0 { return true }
            if i == 1 { return t.termId == nil }
            guard let term else { return false }
            if t.termId == term.id { return true }
            return t.termId == nil && t.dailyGoals.contains { term.covers($0.day) }
        }
        let from = term?.start?.startOfDay ?? Date.distantPast
        let to = term?.end?.startOfDay ?? Date.distantFuture
        let totals = SubjectStudyTotals.aggregate(tasks, from: from, to: to, term: term)
        var seen = Set<String>()
        var names: [String] = []
        for n in (term?.subjects ?? []) + Array(totals.keys) {
            let key = n.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            names.append(n)
        }
        names.sort()
        let chosen = names.contains(historySubject) ? historySubject : ""
        let groupNames = names.filter { chosen.isEmpty || $0 == chosen }
        let groupMinutes = groupNames.map { totals[$0] ?? 0 }
        var shown = tasks
        if !chosen.isEmpty {
            shown = tasks.filter { t in t.subject == chosen || t.dailyGoals.contains { $0.creditSubject == chosen } }
        }
        shown.sort { $0.deadline > $1.deadline }
        return TermHistoryData(names: names, groupNames: groupNames, groupMinutes: groupMinutes, tasks: shown)
    }

    private var historyView: some View {
        let data = historyData()
        let options = historyOptions
        let slice = ShellPaging.slice(data.tasks, page: historyPage, size: 10)
        let total = data.groupMinutes.reduce(0, +)
        let completed = data.tasks.filter(\.isCompleted).count
        return DialogFrame("학기별 공부 기록", width: 550) {
            FormField("기간") {
                Picker("", selection: $historyIndex) {
                    ForEach(0..<options.count, id: \.self) { k in
                        Text(options[k]).tag(k)
                    }
                }
                .labelsHidden()
                .controlSize(.large)
            }
            FormField("과목") {
                Picker("", selection: $historySubject) {
                    Text("전체 과목").tag("")
                    ForEach(data.names, id: \.self) { n in
                        Text(n).tag(n)
                    }
                }
                .labelsHidden()
                .controlSize(.large)
            }
            Text("총 공부시간 " + WorkloadPlan.duration(total)).ff(18, bold: true).foregroundStyle(Theme.ink)
            ForEach(0..<data.groupNames.count, id: \.self) { k in
                Text(data.groupNames[k] + " · " + WorkloadPlan.duration(data.groupMinutes[k])).ff(14).foregroundStyle(Theme.ink)
            }
            Text("일정 \(data.tasks.count)개 · 완료 \(completed)개").ff(13).foregroundStyle(Theme.muted)
            ForEach(slice) { t in
                HStack(spacing: 8) {
                    Text(t.title + " · " + t.effectiveKind).ff(13).foregroundStyle(Theme.ink)
                    FocusLink("학기 지정") { beginAssign(t) }
                }
            }
            Pager(page: $historyPage, pages: ShellPaging.pages(data.tasks.count, 10), count: data.tasks.count)
            ShellWideButton("목록으로") { mode = .list }
        }
        .frame(height: ShellPaging.height(620))
        .onChange(of: historyIndex) { _, _ in historyPage = 0 }
        .onChange(of: historySubject) { _, _ in historyPage = 0 }
    }

    // MARK: 학기 지정 (420)

    private func beginAssign(_ t: TaskItem) {
        assignTask = t
        let periods = model.prefs.academicPeriods
        let index = periods.firstIndex(where: { $0.id == t.termId }) ?? -1
        assignIndex = max(0, index + 1)
        assignError = ""
        mode = .assign
    }

    private var assignView: some View {
        let periods = model.prefs.academicPeriods
        let options = ["미지정"] + periods.map(\.title)
        return DialogFrame("학기 지정", width: 420) {
            Picker("", selection: $assignIndex) {
                ForEach(0..<options.count, id: \.self) { k in
                    Text(options[k]).tag(k)
                }
            }
            .labelsHidden()
            .controlSize(.large)
            StatusText(text: assignError)
            ShellWideButton("저장", role: .primary) { saveAssign() }
            ShellWideButton("취소") { mode = .history }
        }
    }

    private func saveAssign() {
        guard model.canPlanChanges else {
            assignError = "저장 상태를 먼저 복구하세요."
            return
        }
        guard let chosen = assignTask else { return }
        let before = model.task(chosen.id) ?? chosen
        let periods = model.prefs.academicPeriods
        var draft = before
        draft.termId = (assignIndex > 0 && assignIndex - 1 < periods.count) ? periods[assignIndex - 1].id : nil
        let r = model.commitTaskDetails(draft, isNew: false, previous: before)
        if !r.ok {
            assignError = r.message
            return
        }
        mode = .history
    }
}

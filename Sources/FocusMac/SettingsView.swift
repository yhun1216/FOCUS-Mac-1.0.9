import SwiftUI
import FocusCore

// 설정 page, laid out like Windows 1.9.3 in the Mac 1.0.8 style:
// left  = 공부 목표 · 피드백 · 보고 · 집중 · 글꼴 · 데이터
// right = 화면 · 알림 · 튜토리얼 · 안내 · 시간표 · 일정
// Every row: name and help on the left, the control on the right, saved at once ("저장됨 ✓"),
// with a thin line between rows of one card (Windows 1.8.5).
struct SettingsView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) {
                GoalSettingsCard()
                FeedbackSettingsCard()
                FocusSettingsCard()
                FontSettingsCard()
                DataSettingsCard()
                Text("FOCUS · 만든 사람 이동훈\n© 2026 이동훈. All rights reserved.")
                    .ff(12)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 2)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            VStack(spacing: 10) {
                ScreenSettingsCard()
                HelpSettingsCard()
                ScheduleSettingsCard()
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Building blocks

/// A settings card: title, optional lead, rows separated by thin lines.
struct SettingsCard<Content: View>: View {
    var title: String
    var lead: String? = nil
    @ViewBuilder var content: Content

    init(_ title: String, lead: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.lead = lead
        self.content = content()
    }

    var body: some View {
        FocusCard(title) {
            if let lead {
                Text(lead).ff(12.5).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                content
            }
        }
    }
}

/// Hairline between two rows of one card (Windows 1.8.5).
struct SettingDivider: View {
    var body: some View {
        Rectangle().fill(MacAppearance.quietBorder).frame(height: 0.75)
    }
}

/// Name + help on the left, control on the right, status under it.
struct SettingRow<Control: View>: View {
    var label: String
    var help: String? = nil
    var status: SettingStatus? = nil
    @ViewBuilder var control: Control

    init(_ label: String, help: String? = nil, status: SettingStatus? = nil, @ViewBuilder control: () -> Control) {
        self.label = label
        self.help = help
        self.status = status
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).ff(13.5, bold: true).foregroundStyle(Theme.ink)
                    if let help {
                        Text(help).ff(12).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                control
            }
            if let status, !status.text.isEmpty {
                Text(status.text).ff(11.5).foregroundStyle(status.error ? Theme.errorInk : Theme.successInk)
            }
        }
        .padding(.vertical, 9)
    }
}

/// Row that opens something (›).
struct SettingLink: View {
    var label: String
    var help: String? = nil
    var action: () -> Void

    init(_ label: String, help: String? = nil, action: @escaping () -> Void) {
        self.label = label
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).ff(13.5, bold: true).foregroundStyle(Theme.ink)
                    if let help {
                        Text(help).ff(12).foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(MacControlFeedback(pressed: false, radius: MacAppearance.rowRadius))
    }
}

struct SettingStatus: Equatable {
    var text = ""
    var error = false

    static func saved(_ error: String?) -> SettingStatus {
        SettingStatus(text: error ?? "저장됨 ✓", error: error != nil)
    }
}

/// Integer box with a unit. Saves on Return or when focus leaves.
struct SettingNumber: View {
    var value: Int
    var unit: String
    var range: ClosedRange<Int>
    var width: CGFloat = 70
    var apply: (Int) -> String?
    @Binding var status: SettingStatus
    @State private var text = ""
    @State private var last = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .ff(14)
                .padding(.horizontal, 8)
                .frame(width: width, height: 30)
                .macField(focused: focused)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, now in
                    if !now { commit() }
                }
            Text(unit).ff(12.5).foregroundStyle(Theme.muted)
        }
        .onAppear {
            text = String(value)
            last = value
        }
    }

    private func commit() {
        guard let v = Int(text.trimmingCharacters(in: .whitespaces)), range.contains(v) else {
            status = SettingStatus(text: "\(range.lowerBound)~\(range.upperBound)\(unit)로 입력하세요.", error: true)
            return
        }
        if v == last { return }
        let error = apply(v)
        if error == nil {
            last = v
        } else {
            text = String(last)
        }
        status = .saved(error)
    }
}

/// Saves Preferences, restoring the old value when the save fails.
@MainActor
private func savePrefs(_ model: AppModel, after: (() -> Void)? = nil, _ change: (inout Preferences) -> Void) -> String? {
    let old = model.prefs
    var next = model.prefs
    change(&next)
    model.prefs = next
    if let error = model.savePrefsQuietly() {
        model.prefs = old
        return error
    }
    after?()
    return nil
}

// MARK: - 공부 목표

private struct GoalSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @State private var hours = ""
    @State private var minutes = ""
    @State private var goalStatus = SettingStatus()
    @State private var restStatus = SettingStatus()
    @State private var rest = 0.0
    @State private var weekdaySheet = false
    @FocusState private var goalFocus: Bool

    var body: some View {
        SettingsCard("공부 목표") {
            SettingRow("하루 공부 목표 (기본)", help: "요일별 목표를 따로 정하지 않은 날에 쓰여요.", status: goalStatus) {
                HStack(spacing: 4) {
                    box($hours)
                    Text("시간").ff(12.5).foregroundStyle(Theme.muted)
                    box($minutes)
                    Text("분").ff(12.5).foregroundStyle(Theme.muted)
                }
            }
            SettingDivider()
            SettingLink("요일별 목표", help: model.prefs.weekdayGoals.isEmpty ? "모든 요일이 기본값" : "\(model.prefs.weekdayGoals.count)개 요일을 따로 정함") {
                weekdaySheet = true
            }
            SettingDivider()
            SettingRow("일정 사이 쉬는 시간", help: "자동 배치·다시 배치할 때 일정 사이에 비워 둘 시간", status: restStatus) {
                HStack(spacing: 8) {
                    Slider(value: $rest, in: 0...60, step: 5, onEditingChanged: { editing in
                        if !editing { saveRest() }
                    })
                    .frame(width: 140)
                    Text("\(Int(rest))분").ff(12.5, bold: true).foregroundStyle(Theme.ink).frame(width: 38, alignment: .trailing)
                }
            }
        }
        .onAppear {
            hours = String(model.prefs.dailyGoalMinutes / 60)
            minutes = String(format: "%02d", model.prefs.dailyGoalMinutes % 60)
            rest = Double(model.prefs.scheduleRestMinutes)
        }
        .sheet(isPresented: $weekdaySheet) { WeekdayGoalView().environmentObject(model) }
    }

    private func box(_ text: Binding<String>) -> some View {
        TextField("", text: text)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .ff(14)
            .padding(.horizontal, 8)
            .frame(width: 48, height: 30)
            .macField()
            .focused($goalFocus)
            .onSubmit(saveGoal)
            .onChange(of: goalFocus) { _, now in
                if !now { saveGoal() }
            }
    }

    private func saveGoal() {
        guard let h = Int(hours.trimmingCharacters(in: .whitespaces)), let m = Int(minutes.trimmingCharacters(in: .whitespaces)),
              h >= 0, m >= 0, m <= 59, h * 60 + m >= 1, h * 60 + m <= 1440 else {
            goalStatus = SettingStatus(text: "1분~24시간 사이로 입력하세요.", error: true)
            return
        }
        if h * 60 + m == model.prefs.dailyGoalMinutes { return }
        goalStatus = .saved(savePrefs(model) { $0.dailyGoalMinutes = h * 60 + m })
    }

    private func saveRest() {
        let v = Int(rest)
        if v == model.prefs.scheduleRestMinutes { return }
        restStatus = .saved(savePrefs(model) { $0.scheduleRestMinutes = v })
    }
}

// MARK: - 피드백 · 보고

private struct FeedbackSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @State private var advanced = false
    @State private var statuses: [String: SettingStatus] = [:]

    var body: some View {
        SettingsCard("피드백 · 보고") {
            toggle("공부 피드백", help: "공부 중 일정 간격으로 짧은 코치 문구를 보여줘요.", key: "coach",
                   get: { $0.coachEnabled }, set: { $0.coachEnabled = $1 }, after: model.coachModeChanged)
            SettingDivider()
            toggle("하루 첫 브리핑 자동 표시", help: nil, key: "briefing",
                   get: { $0.autoBriefing }, set: { $0.autoBriefing = $1 })
            SettingDivider()
            toggle("실소요시간 입력", help: "진행률을 올리거나 완료할 때 실제로 걸린 시간을 물어봐요.", key: "actual",
                   get: { $0.askActualDuration }, set: { $0.askActualDuration = $1 })
            SettingDivider()
            Button {
                withAnimation(MacAppearance.motion(false)) { advanced.toggle() }
            } label: {
                Text(advanced ? "고급 설정 ▴" : "고급 설정 ▾").ff(13, bold: true).foregroundStyle(Theme.accent)
                    .padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            if advanced {
                SettingDivider()
                SettingRow("피드백 간격", status: statuses["interval"]) {
                    SettingNumber(value: model.prefs.coachIntervalMinutes, unit: "분", range: 15...180,
                                  apply: { v in savePrefs(model, after: model.coachModeChanged) { $0.coachIntervalMinutes = v } },
                                  status: binding("interval"))
                }
                SettingDivider()
                SettingRow("시작 대기 배터리 기준", help: "상태 표시줄 배터리가 줄어들기 시작하는 시점", status: statuses["wait"]) {
                    SettingNumber(value: model.prefs.startWaitMinutes, unit: "분", range: 15...1440,
                                  apply: { v in savePrefs(model) { $0.startWaitMinutes = v } },
                                  status: binding("wait"))
                }
                SettingDivider()
                SettingRow("기회비용 계산용 시급 (선택)", help: "0이면 오늘 결산에서 금액을 숨겨요.", status: statuses["wage"]) {
                    SettingNumber(value: model.prefs.hourlyWage, unit: "원", range: 0...1_000_000, width: 96,
                                  apply: { v in savePrefs(model) { $0.hourlyWage = v } },
                                  status: binding("wage"))
                }
            }
        }
    }

    private func binding(_ key: String) -> Binding<SettingStatus> {
        Binding(get: { statuses[key] ?? SettingStatus() }, set: { statuses[key] = $0 })
    }

    private func toggle(_ label: String, help: String?, key: String,
                        get: @escaping (Preferences) -> Bool, set: @escaping (inout Preferences, Bool) -> Void,
                        after: (() -> Void)? = nil) -> some View {
        SettingRow(label, help: help, status: statuses[key]) {
            Toggle("", isOn: Binding(
                get: { get(model.prefs) },
                set: { on in statuses[key] = .saved(savePrefs(model, after: after) { set(&$0, on) }) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}

// MARK: - 집중

private struct FocusSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @State private var focusStatus = SettingStatus()
    @State private var breakStatus = SettingStatus()

    var body: some View {
        SettingsCard("집중", lead: "스톱워치는 2시간에 알리고, 3시간 연속이면 자동으로 일시정지해요.") {
            SettingRow("기본 집중 시간", status: focusStatus) {
                SettingNumber(value: model.prefs.focusMinutes, unit: "분", range: 1...120,
                              apply: { v in savePrefs(model) { $0.focusMinutes = v } }, status: $focusStatus)
            }
            SettingDivider()
            SettingRow("휴식 시간", status: breakStatus) {
                SettingNumber(value: model.prefs.breakMinutes, unit: "분", range: 1...60,
                              apply: { v in savePrefs(model) { $0.breakMinutes = v } }, status: $breakStatus)
            }
        }
    }
}

// MARK: - 글꼴 (Windows 1.9.0)

private struct FontSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @State private var status = SettingStatus()

    var body: some View {
        SettingsCard("글꼴") {
            SettingRow("글꼴 선택", help: "앱 전체 글자 모양. 모두 함께 설치된 무료 글꼴(OFL)이에요.", status: status) {
                Menu {
                    ForEach(FocusFont.choices, id: \.id) { choice in
                        Button {
                            if choice.id != model.fontKey {
                                status = .saved(model.setFont(choice.id))
                            }
                        } label: {
                            // Each choice is shown in its own font.
                            Text(choice.label).font(FocusFont.font(14, bold: false, id: choice.id))
                        }
                    }
                } label: {
                    Text(FocusFont.choice(model.fontKey).label).ff(13.5)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 30)
                .macField()
            }
        }
    }
}

// MARK: - 데이터 (Windows 1.9.3: left column; reset button on the right of 주의)

private struct DataSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var confirmFirst = false
    @State private var confirmSecond = false
    @State private var result: String?

    var body: some View {
        SettingsCard("데이터") {
            SettingLink("자동 백업 · 복원", help: "공부 기록과 일정 전체를 백업하거나 되돌려요.") {
                dialogs.open(.backup)
            }
            SettingDivider()
            SettingLink("데이터 폴더 열기", help: "Finder에서 저장 위치를 보여줘요.") {
                model.revealDataFolder()
            }
            SettingDivider()
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("주의").ff(13.5, bold: true).foregroundStyle(Theme.errorInk)
                    Text("일정·메모·집중 타이머 기록·결산·공부 불가 시간·학기·목표·밤샘 기록·모든 설정이 지워지고 처음 설치한 상태가 돼요. 지우기 전에 전체 백업을 만들어요.")
                        .ff(12).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("전체 초기화 (처음 상태로)") {
                    if let blocker = model.fullResetBlocker {
                        result = blocker
                    } else {
                        confirmFirst = true
                    }
                }
                .focusButton(.danger, size: 13, compact: true)
                .overlay(RoundedRectangle(cornerRadius: MacAppearance.controlRadius, style: .continuous)
                    .strokeBorder(Theme.errorInk, lineWidth: 1).allowsHitTesting(false))
            }
            .padding(.vertical, 9)
        }
        .alert("전체 초기화", isPresented: $confirmFirst) {
            Button("취소", role: .cancel) {}
            Button("다음", role: .destructive) { confirmSecond = true }
        } message: {
            Text("FOCUS를 처음 설치한 상태로 되돌릴까요?\n\n지워지는 것: 모든 일정·시험·과제·프로젝트와 세부 계획, 메모, 집중 타이머·스톱워치 기록과 공부 기록, 결산 성적표, 공부 불가 시간(수업·알바·취침), 학기·과목·목표, 밤샘 기록, 개인화 기억, 모든 설정(테마·알림·글꼴·수강신청 시계 보정 포함).\n\n지우기 전에 전체 백업을 만들어요. 설정 → 자동 백업 · 복원에서 되돌릴 수 있어요.")
        }
        .alert("전체 초기화 확인", isPresented: $confirmSecond) {
            Button("취소", role: .cancel) {}
            Button("전부 지우기", role: .destructive) { result = model.resetEverything() }
        } message: {
            Text("정말 전부 지울까요? 이 작업은 백업 복원으로만 되돌릴 수 있어요.")
        }
        .alert("전체 초기화", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
            Button("확인") { result = nil }
        } message: {
            Text(result ?? "")
        }
    }
}

// MARK: - 화면 · 알림

private struct ScreenSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var statuses: [String: SettingStatus] = [:]

    var body: some View {
        SettingsCard("화면 · 알림") {
            SettingRow("테마") {
                Picker("", selection: Binding(
                    get: { model.theme },
                    set: { next in if next != model.theme { model.toggleTheme() } })) {
                    Text("화이트").tag("light")
                    Text("다크").tag("dark")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
            }
            SettingDivider()
            SettingRow("테마 자동 전환", status: statuses["auto"]) {
                Picker("", selection: Binding(
                    get: { ["system", "time"].contains(model.prefs.themeMode) ? model.prefs.themeMode : "manual" },
                    set: { mode in
                        model.setThemeMode(mode)
                        statuses["auto"] = .saved(nil)
                    })) {
                    Text("수동 전환").tag("manual")
                    Text("macOS 설정에 맞춤").tag("system")
                    Text("시간대 (07:00~19:00 화이트)").tag("time")
                }
                .labelsHidden()
                .frame(width: 210)
            }
            SettingDivider()
            SettingRow("마감 알림", help: "마감 1시간 / 10분 전과 기한에 알려줘요.", status: statuses["alerts"]) {
                Toggle("", isOn: Binding(
                    get: { model.prefs.alerts },
                    set: { on in statuses["alerts"] = .saved(savePrefs(model) { $0.alerts = on }) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            SettingDivider()
            SettingRow("전체 화면 앱 사용 중 알림 미루기", status: statuses["full"]) {
                Toggle("", isOn: Binding(
                    get: { model.prefs.hideFullscreen },
                    set: { on in statuses["full"] = .saved(savePrefs(model) { $0.hideFullscreen = on }) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            SettingDivider()
            SettingRow("메뉴 막대 짧게 표시", help: "노치 있는 맥북용. 'F 2/5'나 타이머만 보여요. 길면 자동으로도 줄어요.", status: statuses["compact"]) {
                Toggle("", isOn: Binding(
                    get: { model.prefs.menuCompact },
                    set: { on in statuses["compact"] = .saved(savePrefs(model) { $0.menuCompact = on }) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            SettingDivider()
            SettingLink("위젯 · 메뉴 막대 설정", help: "위젯 크기 · 투명도 · 표시 방식") {
                dialogs.open(.widgetSettings)
            }
        }
    }
}

// MARK: - 튜토리얼 · 안내 (Windows 1.9.2)

private struct HelpSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState

    var body: some View {
        SettingsCard("튜토리얼 · 안내") {
            SettingLink("시작 퀘스트 다시 하기", help: "기능을 하나씩 직접 해보는 튜토리얼") {
                model.startQuest(restart: true)
                shell.navigate(.today)
            }
            SettingDivider()
            SettingLink("단계별 튜토리얼") { dialogs.open(.tutorial) }
            SettingDivider()
            SettingLink("처음 사용 안내 · 빠른 설정") { dialogs.open(.onboarding) }
            SettingDivider()
            SettingLink("용어 안내", help: "공부한 시간 · 남은 할 일 · 공부할 수 있는 시간") { dialogs.open(.glossary) }
        }
    }
}

// MARK: - 시간표 · 일정

private struct ScheduleSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var start = ""
    @State private var status = SettingStatus()
    @FocusState private var focused: Bool

    var body: some View {
        SettingsCard("시간표 · 일정") {
            SettingRow("하루 시작 시각", help: "주간 시간표의 하루 칸을 나누는 기준이에요. 보통 기상 시각.", status: status) {
                TextField("", text: $start)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .ff(14)
                    .padding(.horizontal, 8)
                    .frame(width: 70, height: 30)
                    .macField(focused: focused)
                    .focused($focused)
                    .onSubmit(save)
                    .onChange(of: focused) { _, now in
                        if !now { save() }
                    }
            }
            SettingDivider()
            SettingLink("공부 불가 시간", help: blockHelp) { dialogs.open(.unavailable) }
            SettingDivider()
            SettingLink("특수 이벤트 · 여행 일정", help: model.prefs.academicEvents.isEmpty ? nil : "\(model.prefs.academicEvents.count)개") {
                dialogs.open(.events)
            }
            SettingDivider()
            SettingLink("학기 · 방학 · 과목 관리", help: model.prefs.academicPeriods.isEmpty ? nil : "\(model.prefs.academicPeriods.count)개") {
                dialogs.open(.periods)
            }
            SettingDivider()
            SettingLink("개인화 데이터", help: "과목·일정 기억, 예상시간 추천에 쓰이는 기록") { dialogs.open(.personalization) }
        }
        .onAppear {
            let m = model.prefs.timetableStartMinute
            start = String(format: "%02d:%02d", m / 60, m % 60)
        }
    }

    private var blockHelp: String {
        let blocks = model.prefs.unavailableBlocks
        if blocks.isEmpty { return "수업·알바·취침 등" }
        let sleep = blocks.filter(\.isSleep).count
        return "\(blocks.count)개" + (sleep > 0 ? " · 취침 \(sleep)개는 시간표에서 접혀요" : "")
    }

    private func save() {
        guard let minute = ClockText.parse(start), minute >= 0, minute < 1440 else {
            status = SettingStatus(text: "HH:mm으로 입력하세요.", error: true)
            return
        }
        start = String(format: "%02d:%02d", minute / 60, minute % 60)
        if minute == model.prefs.timetableStartMinute { return }
        status = .saved(savePrefs(model) { $0.timetableStartMinute = minute })
    }
}

// MARK: - 용어 안내 (Windows 1.5.8 glossary)

struct GlossaryDialog: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DialogFrame("FOCUS 시간 용어 안내", width: 520) {
            Text("FOCUS는 시간을 세 단어로만 말해요.").ff(15, bold: true).foregroundStyle(Theme.ink)
            term("공부한 시간", "오늘 실제로 공부한 시간이에요. 진도를 올리거나 완료하면 예상시간만큼, 실소요시간을 입력하면 그 시간만큼 쌓여요. 하루는 오전 6시에 바뀌어요.",
                 "예: 오늘 공부한 시간 6시간 30분")
            term("남은 할 일", "계획 중 아직 남은 공부예요. 예상시간 × (100% − 진행률)을 더한 값이고, 생활 일정은 빼요.",
                 "예: 예상 1시간짜리를 60% 했다면 24분 남음")
            term("공부할 수 있는 시간", "지금부터 그 시점까지 매일 06~23시 중 수업·알바·취침 같은 공부 불가 시간과 고정 일정을 뺀 빈 시간이에요.",
                 "예: 남은 할 일이 이보다 많으면 '시간 부족'으로 표시돼요.")
            Text("이 안내는 설정 → 튜토리얼 · 안내 → 용어 안내에서 다시 볼 수 있어요.").ff(12).foregroundStyle(Theme.muted)
            HStack {
                Spacer()
                Button("알겠어요") { dismiss() }.focusButton(.primary)
            }
        }
    }

    private func term(_ name: String, _ text: String, _ example: String) -> some View {
        FocusCard {
            Text(name).ff(15, bold: true).foregroundStyle(Theme.accent)
            Text(text).ff(13).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(example).ff(12).foregroundStyle(Theme.muted)
        }
    }
}

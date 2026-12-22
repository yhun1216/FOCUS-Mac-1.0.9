import SwiftUI
import FocusCore

/// "FOCUS 시작하기" onboarding (§3.21, 510 wide): 내 공부 루틴 설정.
struct OnboardingDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var goal = ""
    @State private var wake: Int? = 360
    @State private var actual = false
    @State private var coach = true
    @State private var status = ""
    @State private var loaded = false

    var body: some View {
        DialogFrame("FOCUS 시작하기", width: 510) {
            Text("내 공부 루틴 설정").ff(20, bold: true).foregroundStyle(Theme.ink)
            FormField("하루 공부 목표 (분)") {
                FocusTextField(placeholder: "360", text: $goal)
            }
            FormField("주간 시간표 시작 시각") {
                TimeInput(minutes: $wake)
            }
            ShellCheckBox(title: "공부를 끝낼 때 실제 소요시간 입력", isOn: $actual)
                .padding(.top, 9)
                .padding(.bottom, 5)
            ShellCheckBox(title: "공부 피드백 표시", isOn: $coach)
                .padding(.vertical, 5)
            Text("① 일정 관리에서 공부를 등록하세요. 시험·과제·프로젝트에는 세부 계획을 만들 수 있습니다.\n② 위젯이나 오늘 화면에서 완료율을 반영하세요.\n③ 오늘 공부 종료로 성적표를 확인하세요. 잘못 마감했다면 결산 취소가 가능합니다.")
                .ff(13)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            StatusText(text: status)
            ShellWideButton("저장하고 시작", role: .primary) { save() }
                .keyboardShortcut(.defaultAction)
            ShellWideButton("나중에") { dialogs.close() }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if loaded { return }
        loaded = true
        model.showOnboarding = false
        goal = String(model.prefs.dailyGoalMinutes)
        wake = model.prefs.timetableStartMinute
        actual = model.prefs.askActualDuration
        coach = model.prefs.coachEnabled
    }

    private func save() {
        guard let minutes = Int(goal.trimmingCharacters(in: .whitespaces)), minutes >= 1, minutes <= 1440, let clock = wake, clock < 1440 else {
            status = "목표 시간과 HH:mm 시각을 확인하세요."
            return
        }
        let old = model.prefs
        var p = model.prefs
        p.dailyGoalMinutes = minutes
        p.timetableStartMinute = clock
        p.askActualDuration = actual
        p.coachEnabled = coach
        p.onboardingDone = true
        model.prefs = p
        if let error = model.savePrefsQuietly() {
            model.prefs = old
            status = error
            return
        }
        model.coachModeChanged()
        dialogs.close()
    }
}

/// "FOCUS 시작하기" tutorial (§3.21, 490 wide): six stages with 직접 해보기.
struct TutorialDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    @State private var step = 0
    @State private var status = ""
    @State private var loaded = false

    private static let stages = ["첫 할 일 등록", "시험·과제 등록", "세부계획 작성", "주간 시간표에서 이동", "집중 타이머 사용", "오늘 공부 결산"]
    private static let descriptions = [
        "일정 이름과 시작·종료 시간을 정하세요.",
        "마감일이 있는 시험이나 과제를 추가하세요.",
        "시험·과제·프로젝트에서 세부계획 추가를 눌러 이름과 시간을 작성하세요.",
        "진행률 창에서 시간표 이동을 선택하거나 주간 시간표에서 일정을 살펴보세요.",
        "집중할 공부를 선택하고 타이머를 사용해 보세요.",
        "오늘 목표와 완료 기록을 확인하고 원할 때 오늘 공부를 종료합니다."
    ]

    private var count: Int { TutorialDialog.stages.count }

    var body: some View {
        DialogFrame("FOCUS 시작하기", width: 490) {
            Text("\(step + 1) / \(count)").ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.study))
            Battery(level: Double(step + 1) / Double(count), color: Theme.accent, height: 5)
            Text(TutorialDialog.stages[step]).ff(20, bold: true).foregroundStyle(Theme.ink)
            Text(TutorialDialog.descriptions[step]).ff(14).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ShellWideButton("직접 해보기", role: .primary) { tryIt() }
            StatusText(text: status)
            HStack(spacing: 8) {
                if step > 0 {
                    Button("이전") { move(-1) }
                        .focusButton()
                }
                Button(step == count - 1 ? "마치기" : "다음") {
                    if step == count - 1 {
                        finish()
                    } else {
                        move(1)
                    }
                }
                .focusButton()
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
            ShellWideButton("건너뛰기") { finish() }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if loaded { return }
        loaded = true
        // v1.0.9: TutorialStep now belongs to the start quest; this guide keeps its own place.
        step = min(max(UserDefaults.standard.integer(forKey: "focus.stepTutorial"), 0), count - 1)
    }

    private func move(_ delta: Int) {
        step = min(max(step + delta, 0), count - 1)
        status = ""
        remember()
    }

    private func remember() {
        UserDefaults.standard.set(step, forKey: "focus.stepTutorial")
    }

    private func finish() {
        UserDefaults.standard.set(0, forKey: "focus.stepTutorial")
        dialogs.close()
    }

    /// Windows opens the target on top of the tutorial; the Mac shows one dialog at a time,
    /// so the tutorial closes (its step is remembered) and the target opens.
    private func tryIt() {
        remember()
        switch step {
        case 0:
            dialogs.open(.add(kind: TaskKinds.study, day: Date().startOfDay))
        case 1:
            dialogs.open(.add(kind: TaskKinds.assignment, day: Date().startOfDay))
        case 2:
            if let task = model.activeTasks.first(where: { !$0.isCompleted && $0.effectiveKind != TaskKinds.study }) {
                dialogs.open(.planHub(taskId: task.id))
            } else {
                status = "먼저 시험 또는 과제를 등록하세요."
            }
        case 3:
            dialogs.close()
            shell.navigate(.timetable)
        case 4:
            dialogs.open(.focusTimer)
        default:
            dialogs.close()
            shell.navigate(.today)
        }
    }
}

import SwiftUI
import FocusCore

// FOCUS Mac 1.0.9 — Windows 1.8.1~1.8.4 시작 퀘스트: a game-style tutorial over the real UI.
// A quest card (bottom right) lists the steps; the window dims except the thing to press
// (gold ring), and a short bubble says what to do. Steps that can be detected finish by themselves.
// "접기" folds everything into a small pill; finishing a step unfolds the next one.

struct QuestStep {
    var title: String
    var hint: String
    /// nil = settings page.
    var page: Page?
    var target: String
    var bubble: String
    var done: (@MainActor (AppModel) -> Bool)?
}

enum Quest {
    static let basic = 5

    static let steps: [QuestStep] = [
        // ---- 기본 ----
        QuestStep(title: "과제 하나 넣기", hint: "＋ 일정 추가 → 종류 '과제', 마감 시각", page: .today, target: "add",
                  bubble: "여기 ＋ 일정 추가를 눌러 과제(또는 시험)를 하나 넣어 보세요. 마감 시각만 정하면 돼요.",
                  done: { $0.questDeadlineCount() > $0.questBase[0] }),
        QuestStep(title: "세부 계획 만들기", hint: "과제를 나눠 공부 시간 정하기", page: .schedule, target: "page",
                  bubble: "방금 넣은 과제 카드에서 '세부 계획'을 열어 언제 공부할지 하나 추가해 보세요.",
                  done: { $0.questStepCount() > $0.questBase[1] }),
        QuestStep(title: "주간 시간표에서 옮겨보기", hint: "블록을 끌어서 시간 바꾸기", page: .timetable, target: "page",
                  bubble: "공부 블록을 위아래로 끌어 다른 시간으로 옮겨 보세요. 아래쪽 끝을 당기면 길이도 바뀌어요. 실수하면 ↶로 되돌려요.",
                  done: nil),
        QuestStep(title: "집중 타이머 써보기", hint: "공부할 일을 골라 시작", page: .focus, target: "focus.timer",
                  bubble: "공부할 일을 고르고 시작을 눌러 보세요. 공부한 시간이 자동으로 쌓이고 메뉴 막대에도 타이머가 떠요.",
                  done: { $0.focusActive || $0.prefs.focusRecords.count > $0.questBase[2] }),
        QuestStep(title: "메뉴 막대 위젯", hint: "화면 오른쪽 위", page: .today, target: "rail.widget",
                  bubble: "화면 오른쪽 위 메뉴 막대의 FOCUS에 오늘 할 일과 타이머가 떠 있어요. 누르면 위젯이 열려요. '위젯으로 돌아가기'를 누르면 이 창이 접혀요.",
                  done: nil),
        // ---- 심화 ----
        QuestStep(title: "월간 시간표", hint: "한 달의 마감을 한눈에", page: .calendar, target: "rail.calendar",
                  bubble: "달력에서 한 달의 시험·과제 마감(📝/📌)과 공부 계획을 봐요. 날짜를 누르면 그날 일정이 열려요.", done: nil),
        QuestStep(title: "공부 관리", hint: "과목·진도를 한곳에", page: .study, target: "rail.study",
                  bubble: "과목별 공부와 진도를 모아 보는 곳이에요. 진행률을 여기서 바로 고칠 수 있어요.", done: nil),
        QuestStep(title: "오늘 브리핑 · 마감 위험도", hint: "오늘 화면 위쪽 탭", page: .today, target: "today.tabs",
                  bubble: "위쪽 탭의 '오늘 브리핑'은 앞으로 3일, '마감 위험도'는 시간이 부족한 마감을 보여줘요.", done: nil),
        QuestStep(title: "밀린 계획 다시 배치", hint: "빈 시간에 좌석처럼 놓기", page: .today, target: "page",
                  bubble: "계획이 밀리면 '지난 계획' 옆에 '빈 시간에 다시 배치'가 떠요. 누르면 일주일의 빈 시간과 ⭐ 추천이 보이고, 눌러서 놓으면 돼요.", done: nil),
        QuestStep(title: "제출 완료", hint: "진도와 따로 끝내기", page: .schedule, target: "page",
                  bubble: "과제·프로젝트는 진도가 100%여도 카드의 '✓ 제출 완료'를 눌러야 끝나요. 시험은 시간이 지나면 자동으로 끝나요.", done: nil),
        QuestStep(title: "메모 모아보기", hint: "과제별 메모를 한곳에", page: .notes, target: "rail.notes",
                  bubble: "일정에 쓴 메모가 여기 모여요. 시험 범위나 제출 방법을 적어 두면 시험 기간에 한 번에 훑기 좋아요.", done: nil),
        QuestStep(title: "밤샘 · 공부 불가 시간", hint: "오늘 화면 위쪽", page: .today, target: "today.night",
                  bubble: "'밤샘하기'로 오늘 밤만 취침을 늦출 수 있어요. 설정 → '공부 불가 시간'에 수업·알바·취침을 넣어 두면 추천이 정확해져요.", done: nil),
        QuestStep(title: "오늘 결산", hint: "하루 마무리", page: .review, target: "rail.review",
                  bubble: "하루가 끝나면 오늘 공부를 마감하고 성적표를 받아요. 결산하면 그날 기록이 고정돼요.", done: nil),
        QuestStep(title: "성과 분석", hint: "7일 · 30일 · 학기", page: .analytics, target: "rail.analytics",
                  bubble: "기간별 공부 시간과 목표 달성을 봐요. 요일마다 하루 목표를 다르게 정할 수도 있어요.", done: nil),
        QuestStep(title: "수강신청 시계", hint: "0.01초 서버 시계", page: .focus, target: "page",
                  bubble: "집중 세션의 '수강신청 도우미'에서 메뉴 막대를 0.01초 시계로 바꿀 수 있어요. 학교 사이트 서버 시간에 자동으로 맞춰요.", done: nil),
        QuestStep(title: "설정", hint: "테마 · 알림 · 목표 · 글꼴", page: nil, target: "rail.settings",
                  bubble: "테마, 알림, 하루 목표, 글꼴, 퀘스트 다시 하기는 설정에 있어요. 끝까지 해줘서 고마워요!", done: nil),
    ]
}

@MainActor
extension AppModel {
    func questDeadlineCount() -> Int {
        tasks.filter { [TaskKinds.assignment, TaskKinds.exam, TaskKinds.project].contains($0.effectiveKind) }.count
    }

    func questStepCount() -> Int {
        tasks.filter { [TaskKinds.assignment, TaskKinds.exam, TaskKinds.project].contains($0.effectiveKind) }
            .reduce(0) { $0 + $1.steps.count }
    }

    var questStep: Int {
        min(max(prefs.tutorialStep, 0), Quest.steps.count - 1)
    }

    func startQuest(restart: Bool) {
        if restart || prefs.tutorialStep >= Quest.steps.count {
            prefs.tutorialStep = 0
            prefs.tutorialDone = false
            _ = savePrefsQuietly()
        }
        questMini = false
        questBaseline()
        questOn = true
    }

    func questBaseline() {
        questBase = [questDeadlineCount(), questStepCount(), prefs.focusRecords.count]
    }

    func stopQuest() {
        questOn = false
    }

    /// "퀘스트 끝내기": never show it again by itself.
    func finishQuest() {
        prefs.tutorialDone = true
        _ = savePrefsQuietly()
        questOn = false
    }

    func questTick() {
        guard questOn, questMilestone == nil else { return }
        if Quest.steps[questStep].done?(self) == true {
            questAdvance()
        }
    }

    func questBack() {
        prefs.tutorialStep = max(0, questStep - 1)
        _ = savePrefsQuietly()
        questBaseline()
    }

    func questAdvance() {
        let next = prefs.tutorialStep + 1
        questMini = false // a finished step unfolds the next instruction
        prefs.tutorialStep = next
        if next >= Quest.steps.count { prefs.tutorialDone = true }
        _ = savePrefsQuietly()
        questBaseline()
        if next == Quest.basic || next >= Quest.steps.count {
            questMilestone = next
        }
        if next >= Quest.steps.count { questOn = false }
    }
}

// MARK: - Spotlight targets

struct QuestTargetKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks a view the start quest can spotlight.
    func questTarget(_ id: String) -> some View {
        anchorPreference(key: QuestTargetKey.self, value: .bounds) { [id: $0] }
    }
}

// MARK: - Overlay (installed on the manager's root view)

struct QuestOverlay: ViewModifier {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var shell: ShellState
    @State private var shownStep = -1

    private static let night = Color(red: 30 / 255, green: 42 / 255, blue: 74 / 255)
    private static let gold = Color(red: 242 / 255, green: 198 / 255, blue: 106 / 255)
    private static let soft = Color(red: 154 / 255, green: 166 / 255, blue: 191 / 255)

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(QuestTargetKey.self) { anchors in
                GeometryReader { geo in
                    if model.questOn {
                        layer(anchors, geo)
                    }
                }
            }
            .onAppear(perform: openPage)
            .onChange(of: model.prefs.tutorialStep) { _, _ in openPage() }
            .onChange(of: model.questOn) { _, on in
                shownStep = -1
                if on { openPage() }
            }
            .alert(milestoneTitle, isPresented: Binding(get: { model.questMilestone != nil }, set: { if !$0 { model.questMilestone = nil } })) {
                if model.questMilestone == Quest.basic {
                    Button("나중에", role: .cancel) {
                        model.questMilestone = nil
                        model.stopQuest()
                    }
                    Button("심화 퀘스트 계속") { model.questMilestone = nil }
                } else {
                    Button("좋아요") { model.questMilestone = nil }
                }
            } message: {
                Text(model.questMilestone == Quest.basic
                     ? "기본은 끝났어요!\n이제 일정 넣기 → 계획 → 시간표 → 집중까지 다 해봤어요. 남은 기능(월간 시간표, 다시 배치, 메모, 결산, 분석, 밤샘, 수강신청 시계…)도 하나씩 둘러볼까요? 화면만 보면 되는 짧은 단계예요."
                     : "FOCUS의 기능을 전부 둘러봤어요!\n설정 → '시작 퀘스트 다시 하기'로 언제든 다시 볼 수 있어요.")
            }
    }

    private var milestoneTitle: String {
        model.questMilestone == Quest.basic ? "🎉 기본 퀘스트 완료" : "🏆 모든 퀘스트 완료"
    }

    /// Opens the step's page once, when the step starts.
    private func openPage() {
        guard model.questOn else { return }
        let step = model.questStep
        if shownStep == step { return }
        shownStep = step
        if let page = Quest.steps[step].page {
            if shell.showSettings || model.page != page { shell.navigate(page) }
        } else {
            shell.showSettings = true
        }
    }

    @ViewBuilder
    private func layer(_ anchors: [String: Anchor<CGRect>], _ geo: GeometryProxy) -> some View {
        let step = model.questStep
        let quest = Quest.steps[step]
        let size = geo.size
        if model.questMini {
            pill(step, quest)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(18)
        } else {
            let spot: CGRect? = anchors[quest.target].map { geo[$0].insetBy(dx: -4, dy: -4).intersection(CGRect(origin: .zero, size: size)) }
                .flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
            ZStack(alignment: .topLeading) {
                // Dim everything except the spotlight; clicks pass through to the real UI.
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: size))
                    if let spot { p.addRoundedRect(in: spot, cornerSize: CGSize(width: 9, height: 9)) }
                }
                .fill(Color(red: 17 / 255, green: 22 / 255, blue: 33 / 255).opacity(0.41), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                if let spot {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Self.gold, lineWidth: 3)
                        .frame(width: spot.width, height: spot.height)
                        .offset(x: spot.minX, y: spot.minY)
                        .allowsHitTesting(false)
                }
                bubble(step, quest)
                    .frame(width: 284)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(bubbleOrigin(spot, size))
                card(step)
                    .frame(width: 318)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(18)
            }
        }
    }

    /// Windows 1.8.3 placement: a whole page → bottom-left corner (or right of it if there is room);
    /// a small target → left of it when there is room, otherwise right of it.
    private func bubbleOrigin(_ spot: CGRect?, _ size: CGSize) -> CGSize {
        let bw: CGFloat = 284
        let bh: CGFloat = 210
        var x: CGFloat
        var y: CGFloat
        if let s = spot {
            if s.width > 480 && size.width - s.maxX > bw + 30 {
                x = s.maxX + 14
                y = s.minY
            } else if s.width > 480 {
                x = s.minX + 16
                y = size.height - bh - 18
            } else if s.minX > bw + 30 {
                x = s.minX - bw - 14
                y = s.minY
            } else {
                x = s.maxX + 14
                y = s.minY
            }
        } else {
            x = (size.width - bw) / 2
            y = size.height / 3
        }
        return CGSize(width: min(max(8, x), max(8, size.width - bw - 8)), height: min(max(8, y), max(8, size.height - bh - 8)))
    }

    private func bubble(_ step: Int, _ quest: QuestStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(step + 1) / \(Quest.steps.count) · \(step < Quest.basic ? "기본" : "심화")").ff(11).foregroundStyle(Self.soft)
            Text(quest.title).ff(14.5, bold: true).foregroundStyle(.white)
            Text(quest.bubble).ff(13).foregroundStyle(.white).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if quest.done != nil {
                Text("✓ 해내면 자동으로 다음 단계로 넘어가요").ff(11.5).foregroundStyle(Self.gold).padding(.top, 2)
            }
            HStack(spacing: 6) {
                Spacer()
                Button("접기") { model.questMini = true }
                    .buttonStyle(.plain)
                    .ff(13, bold: true)
                    .foregroundStyle(.white)
                    .underline()
                    .help("화면을 가리지 않게 잠깐 접어요")
                if quest.done != nil {
                    Button("이 단계 넘기기") { model.questAdvance() }.focusButton(size: 12.5, compact: true)
                } else {
                    Button("이전") { model.questBack() }
                        .focusButton(size: 12.5, compact: true)
                        .disabled(step == 0)
                    Button(step == Quest.steps.count - 1 ? "완료 🏆" : "다음 ▸") { model.questAdvance() }
                        .focusButton(.primary, size: 12.5, compact: true)
                }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Self.night, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private func pill(_ step: Int, _ quest: QuestStep) -> some View {
        Button {
            model.questMini = false
        } label: {
            Text("🎯 퀘스트 \(step + 1)/\(Quest.steps.count) · \(quest.title)  ▴ 펼치기")
                .ff(12.5, bold: true)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Self.night, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("퀘스트 다시 펼치기")
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    private func card(_ step: Int) -> some View {
        let basic = step < Quest.basic
        let from = basic ? 0 : Quest.basic
        let to = basic ? Quest.basic : Quest.steps.count
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(basic ? "🎯 시작 퀘스트" : "🚀 심화 퀘스트").ff(15, bold: true).foregroundStyle(Theme.ink)
                Spacer()
                Button("—") { model.questMini = true }
                    .focusButton(size: 12, compact: true)
                    .help("잠깐 접기 (화면을 가리지 않게)")
                Button("✕") { model.stopQuest() }
                    .focusButton(size: 12, compact: true)
                    .help("그만하기 (나중에 이어서 할 수 있어요)")
            }
            Text(basic ? "5개만 해보면 기본은 끝! (약 5분)" : "화면만 둘러보면 되는 짧은 단계예요").ff(12).foregroundStyle(Theme.muted)
            Battery(level: Double(step - from) / Double(to - from), color: Theme.tone(.green), height: 6)
                .padding(.vertical, 6)
            ForEach(from..<to, id: \.self) { i in
                let done = i < step
                let current = i == step
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(done ? Theme.tone(.green) : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(done ? Theme.tone(.green) : current ? Theme.accent : Theme.line, lineWidth: 2))
                        .overlay { if done { Text("✓").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.cardFill) } }
                        .frame(width: 18, height: 18)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Quest.steps[i].title)
                            .ff(13, bold: current)
                            .foregroundStyle(done ? Theme.muted : Theme.ink)
                            .strikethrough(done)
                        if current {
                            Text(Quest.steps[i].hint).ff(11.5).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(current ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            HStack {
                Spacer()
                FocusLink("퀘스트 끝내기") { model.finishQuest() }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.5).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

/// Today page card (Windows ManagerDashboard.Today): start or continue the quest.
struct QuestStartCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if !model.prefs.tutorialDone && !model.questOn {
            FocusCard("🎯 시작 퀘스트") {
                let step = min(model.prefs.tutorialStep, Quest.steps.count)
                Text(step == 0 ? "5분이면 기본 사용법을 직접 해보며 익힐 수 있어요." : "\(step)/\(Quest.steps.count) 진행했어요. 이어서 해볼까요?")
                    .ff(13).foregroundStyle(Theme.muted)
                Button(step == 0 ? "시작하기" : "이어하기") { model.startQuest(restart: false) }
                    .focusButton(.primary, size: 13, compact: true)
            }
        }
    }
}

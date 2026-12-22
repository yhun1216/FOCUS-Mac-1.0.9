import SwiftUI
import FocusCore

// Dialogs of the today / focus / review area (Windows inv-widget §3.1, §3.3,
// §3.10, §3.11, manager §6 record dialog, §7 History).

// MARK: - 집중 타이머 (§3.1, 355 wide)

struct FocusTimerDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var choice = 0
    @State private var minutesText = ""
    @State private var error: String?
    @State private var errorAt = Date.distantPast

    private struct Choice {
        var taskId: String?
        var stepId: String?
        var title: String
    }

    private var choices: [Choice] {
        var list = [Choice(taskId: nil, stepId: nil, title: "자유 집중")]
        for task in model.activeTasks where task.countsAsStudy && !task.isCompleted {
            list.append(Choice(taskId: task.id, stepId: nil, title: task.title))
            for step in task.steps where step.effectiveProgress < 100 {
                list.append(Choice(taskId: task.id, stepId: step.id, title: task.title + " · " + step.title))
            }
        }
        return list
    }

    /// Windows writes errors into the title; the 1-second timer replaces them with FocusLabel.
    private var title: String {
        if let error, model.now.timeIntervalSince(errorAt) < 2 { return error }
        return model.focusLabel
    }

    var body: some View {
        let list = choices
        DialogFrame("집중 타이머", width: 355) {
            Text(title)
                .ff(20, bold: true)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            FormField("공부할 일정/세부 단계") {
                Picker("", selection: $choice) {
                    ForEach(list.indices, id: \.self) { index in
                        Text(list[index].title).tag(index)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            }
            FormField("다음 세션 집중 시간 (1~120분)") {
                FocusTextField(placeholder: "25", text: $minutesText)
            }
            VStack(spacing: 6) {
                Button { start(list) } label: { Text("집중 시작").frame(maxWidth: .infinity) }
                    .focusButton(.primary)
                    .keyboardShortcut(.defaultAction)
                Button { togglePause() } label: { Text("일시정지 / 재개").frame(maxWidth: .infinity) }
                    .focusButton()
                Button { model.stopFocus() } label: { Text("타이머 중지").frame(maxWidth: .infinity) }
                    .focusButton()
                Button { dialogs.close() } label: { Text("닫기 (타이머 유지)").frame(maxWidth: .infinity) }
                    .focusButton()
            }
        }
        .onAppear {
            minutesText = String(model.prefs.focusMinutes)
        }
    }

    private func fail(_ message: String) {
        error = message
        errorAt = Date()
    }

    private func start(_ list: [Choice]) {
        if model.focusActive {
            fail("현재 세션을 먼저 종료하거나 재개하세요.")
            return
        }
        guard let minutes = Int(minutesText.trimmingCharacters(in: .whitespaces)), minutes >= 1, minutes <= 120 else {
            fail("1~120분을 입력하세요.")
            return
        }
        let old = model.prefs.focusMinutes
        model.prefs.focusMinutes = minutes
        if let saveError = model.savePrefsQuietly() {
            model.prefs.focusMinutes = old
            fail(saveError)
            return
        }
        let selected = list[min(max(0, choice), list.count - 1)]
        let result = model.startFocus(taskId: selected.taskId, stepId: selected.stepId)
        if !result.succeeded && !result.message.isEmpty {
            fail(result.message)
        }
    }

    private func togglePause() {
        if model.focus?.isPaused == true {
            model.resumeFocus()
        } else {
            model.pauseFocus()
        }
    }
}

// MARK: - 공부 기록 추가 / 수정 (manager §6, 470 wide)

struct FocusRecordDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var recordId: String?
    @State private var loaded = false
    @State private var date = Date().startOfDay
    @State private var start: Int? = 9 * 60
    @State private var end: Int? = 10 * 60
    @State private var subject = ""
    @State private var memo = ""
    @State private var status: String?

    private var editing: FocusRecord? {
        guard let recordId else { return nil }
        return model.prefs.focusRecords.first { $0.id == recordId }
    }

    var body: some View {
        DialogFrame(recordId == nil ? "공부 기록 추가" : "공부 기록 수정", width: 470) {
            FormField("날짜") {
                DateInput(date: requiredDate($date))
            }
            FormField("시작 시간") {
                TimeInput(minutes: $start)
            }
            FormField("종료 시간 (자정 넘김 가능)") {
                TimeInput(minutes: $end)
            }
            FormField("과목") {
                HStack(spacing: 6) {
                    FocusTextField(placeholder: "", text: $subject)
                    subjectMenu
                }
            }
            FormField("공부 내용") {
                FocusTextField(placeholder: "", text: $memo)
            }
            StatusText(text: status)
            Button(recordId == nil ? "공부 기록 추가" : "기록 수정 저장") { save() }
                .focusButton(.primary)
                .keyboardShortcut(.defaultAction)
        }
        .onAppear(perform: load)
    }

    @ViewBuilder
    private var subjectMenu: some View {
        let names = model.subjects
        if !names.isEmpty {
            Menu {
                ForEach(names, id: \.self) { name in
                    Button(name) { subject = name }
                }
            } label: {
                Image(systemName: "list.bullet")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("과목 고르기")
        }
    }

    private func load() {
        if loaded { return }
        loaded = true
        guard let r = editing else { return }
        date = r.start.startOfDay
        start = r.start.secondsOfDay / 60
        end = r.end.secondsOfDay / 60
        subject = r.subject
        memo = r.title
    }

    /// Keeps the original seconds when a time was not changed (Windows edits "HH:mm:ss").
    private func seconds(_ minutes: Int, original: Date?) -> Int {
        guard let original else { return minutes * 60 }
        let s = original.secondsOfDay
        return s / 60 == minutes ? s : minutes * 60
    }

    private func save() {
        guard let a = start, let b = end else {
            status = "날짜와 시각을 확인하세요."
            return
        }
        let r = editing
        if recordId != nil && r == nil {
            status = "기록 시간 범위를 확인하세요."
            return
        }
        let startSeconds = seconds(a, original: r?.start)
        let endSeconds = seconds(b, original: r?.end)
        guard StudyTime.duration(startSeconds, endSeconds) != nil else {
            status = "날짜와 시각을 확인하세요."
            return
        }
        let from = date.startOfDay.adding(seconds: startSeconds)
        let until = StudyTime.endAt(date, startSeconds, endSeconds)
        if let r {
            let result = model.editFocusRecord(r.id, start: from, end: until, subject: subject, title: memo)
            if !result.succeeded {
                status = result.message
                return
            }
        } else {
            let result = model.addFocusRecord(start: from, end: until, subject: subject, title: memo, manual: true)
            if !result.ok {
                status = result.message
                return
            }
        }
        dialogs.close()
    }
}

// MARK: - 오늘 공부 마감 (§3.10, 550 wide)

struct DayCloseDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var loaded = false
    @State private var day = Date().startOfDay
    @State private var rows: [StudyPlanRow] = []
    @State private var continuing = 0
    @State private var percents: [String: String] = [:]
    @State private var dates: [String: Date] = [:]
    @State private var minimums: [String: Date] = [:]
    @State private var reasons: [String: String] = [:]
    @State private var status: String?

    var body: some View {
        DialogFrame("오늘 공부 마감", width: 550) {
            Text("\(Fmt.md.string(from: day)) 오늘 계획 마감").ff(22, bold: true)
            Text("오늘 완료한 비율을 확인하세요. 남은 공부만 새 날짜로 옮깁니다. 응시·제출은 별도 체크합니다.")
                .ff(14)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if continuing > 0 {
                Text("아직 이어질 야간 공부 \(continuing)개는 지금 마감에서 제외합니다. 오전 6시 전까지 같은 공부일로 다시 마감할 수 있어요.")
                    .ff(13, bold: true)
                    .foregroundStyle(Theme.ink(TaskKinds.study))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(rows) { row in
                DayCloseRowCard(row: row,
                                percent: percentBinding(row),
                                date: dateBinding(row),
                                reason: reasonBinding(row))
            }
            if loaded && rows.isEmpty {
                Text("미확인 공부가 없습니다. 오늘 계획을 마감하고 브리핑을 볼 수 있어요.")
                    .ff(15)
                    .foregroundStyle(Theme.successInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            StatusText(text: status)
            HStack(spacing: 8) {
                Button("오늘 계획 체크 완료 · 브리핑") { submit() }
                    .focusButton(.primary)
                    .disabled(model.prompt != nil)
                Button("취소") { dialogs.close() }
                    .focusButton()
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if loaded { return }
        day = model.todayStudyDay
        rows = model.closeDayRows()
        continuing = model.closeDayContinuingCount()
        for row in rows {
            percents[row.key] = String(row.percent)
            let next = model.closeDayDefaultDate(row)
            dates[row.key] = next
            minimums[row.key] = next
            reasons[row.key] = ""
        }
        loaded = true
    }

    private func percentBinding(_ row: StudyPlanRow) -> Binding<String> {
        Binding(get: { percents[row.key] ?? String(row.percent) }, set: { percents[row.key] = $0 })
    }

    /// Earlier dates than the default are blocked (DisplayDateStart).
    private func dateBinding(_ row: StudyPlanRow) -> Binding<Date?> {
        Binding<Date?>(get: { dates[row.key] }, set: { value in
            guard let value else { return }
            let minimum = minimums[row.key] ?? value
            dates[row.key] = value.startOfDay < minimum.startOfDay ? minimum : value.startOfDay
        })
    }

    private func reasonBinding(_ row: StudyPlanRow) -> Binding<String> {
        Binding(get: { reasons[row.key] ?? "" }, set: { reasons[row.key] = $0 })
    }

    private func submit() {
        var changes: [DailyCloseChange] = []
        let message = "완료율 0~100%와 남은 작업의 내일 이후 날짜를 모두 입력해주세요."
        for row in rows {
            let text = (percents[row.key] ?? "").trimmingCharacters(in: .whitespaces)
            guard let p = Int(text), p >= 0, p <= 100 else {
                status = message
                return
            }
            var target = day
            if p < 100 {
                guard let d = dates[row.key], d.startOfDay > row.day.startOfDay, StudyTime.reportDay(row.task, row.step, d) > day else {
                    status = message
                    return
                }
                target = d.startOfDay
            }
            changes.append(DailyCloseChange(row: row, percent: p, date: target, reason: reasons[row.key] ?? ""))
        }
        status = nil
        let m = model
        let submitted = changes
        m.run({ options in m.closeDay(submitted, options: options) }, onFinish: { result in
            switch result {
            case .done:
                // performCloseDay sets showStudyReview; the shell opens the review dialog.
                let ui = TodayUIState.shared
                if ui.navigateAfterClose {
                    ui.navigateAfterClose = false
                    ui.reviewDate = nil
                    m.page = .review
                }
            case .failed(let text):
                if !text.isEmpty { status = text }
            default:
                break
            }
        })
    }
}

/// One due row of the close dialog.
struct DayCloseRowCard: View {
    var row: StudyPlanRow
    @Binding var percent: String
    @Binding var date: Date?
    @Binding var reason: String

    private var value: Int? {
        guard let v = Int(percent.trimmingCharacters(in: .whitespaces)), v >= 0, v <= 100 else { return nil }
        return v
    }

    private var remainingLine: String {
        guard let v = value else { return "0~100%를 입력하세요." }
        if v == 100 { return "완료 · 이동 없음" }
        let estimate = StudyTime.effectiveEstimate(row.task, row.step)
        return "남은 예상 \(WorkloadPlan.duration(TaskItem.remaining(estimate, v)))"
    }

    private var slider: Binding<Double> {
        Binding<Double>(get: { Double(value ?? 0) }, set: { percent = String(Int($0.rounded())) })
    }

    var body: some View {
        FocusCard {
            Text(row.title).ff(16, bold: true).fixedSize(horizontal: false, vertical: true)
            if row.postponedCount > 0 {
                Text(PostponementLog.badge(row.postponedCount)).ff(16, bold: true).foregroundStyle(Theme.errorInk)
            }
            Text("\(row.task.effectiveKind) · 중요도 \(TaskPriority.display(row.task.priority)) · 공식 일정 \(Fmt.monthDayTime.string(from: WorkloadPlan.cutoff(row.task)))")
                .ff(12)
                .foregroundStyle(Theme.muted)
            FormField("실제 완료율 (%)") {
                HStack(spacing: 10) {
                    FocusTextField(placeholder: "0", text: $percent, width: 90)
                    Slider(value: slider, in: 0...100, step: 1)
                        .controlSize(.large)
                }
            }
            Text(remainingLine).ff(13).foregroundStyle(Theme.muted)
            FormField("남은 작업을 할 날짜") {
                DateInput(date: $date)
                    .disabled(value == 100)
            }
            FormField("미루는 이유 (선택)") {
                FocusTextField(placeholder: "", text: $reason)
            }
        }
    }
}

// MARK: - 오늘 공부 종료 · 내일 브리핑 (§3.11, 600 wide)

struct StudyReviewDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var day: Date?
    @State private var review: StudyReview?
    @State private var detailsOpen = false

    var body: some View {
        DialogFrame("오늘 공부 종료 · 내일 브리핑", width: 600) {
            if let review {
                StudyReviewContent(review: review, detailsOpen: $detailsOpen)
            }
            Button("닫기") { dialogs.close() }
                .focusButton(.primary)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 8)
        }
        .onAppear {
            review = model.studyReview()
        }
        .onChange(of: model.tasks) { _, _ in
            review = model.studyReview()
        }
        .onChange(of: model.prefs.dayResults) { _, _ in
            review = model.studyReview()
        }
    }
}

struct StudyReviewContent: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    var review: StudyReview
    @Binding var detailsOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(review.title).ff(22, bold: true)
                Text(review.subtitle).ff(12).foregroundStyle(Theme.muted)
            }
            if review.result != nil {
                gradeCard
            }
            reviewCard
            NightCareEvening(today: review.today)
            if !review.goalLines.isEmpty {
                goalDetails
            }
            movedCard
            tomorrow
            urgent
        }
    }

    private var gradeCard: some View {
        FocusCard {
            HStack {
                Text("오늘 결산 성적표").ff(16, bold: true)
                Spacer()
                if model.canCancelDayClose(review.today) {
                    Button("결산 취소") { cancel() }
                        .focusButton(.danger)
                }
            }
            Text(review.gradeText ?? "자료 없음")
                .ff(34, bold: true)
                .foregroundStyle(Theme.ink(TaskKinds.study))
            if let line = review.actualLine {
                Text(line).ff(14).foregroundStyle(Theme.muted)
            }
            if let explanation = review.explanation {
                Text(explanation).ff(12).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var reviewCard: some View {
        FocusCard {
            Text(review.mood)
                .ff(16, bold: true)
                .foregroundStyle(review.moodWarning ? Theme.errorInk : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(review.summary).ff(14).fixedSize(horizontal: false, vertical: true)
            if let color = review.ratioColor {
                Battery(level: review.ratio, color: TodayPalette.hex(color), height: 13)
                    .padding(.top, 6)
                    .padding(.bottom, 5)
            }
            Text(review.plannedLine).ff(13).foregroundStyle(Theme.muted)
            Text(review.creditedLine).ff(13, bold: true).foregroundStyle(Theme.ink(TaskKinds.study))
            Text(review.footnote).ff(11).foregroundStyle(Theme.muted)
        }
    }

    private var goalDetails: some View {
        DisclosureGroup(isExpanded: $detailsOpen) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(review.goalLines.indices, id: \.self) { index in
                    let line = review.goalLines[index]
                    Text(line.text)
                        .ff(12)
                        .foregroundStyle(line.done ? Theme.successInk : Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            Text("오늘 목표 상세").ff(14, bold: true)
        }
    }

    private var movedCard: some View {
        FocusCard {
            Text(review.movedHeader)
                .ff(18, bold: true)
                .foregroundStyle(review.movedCount > 0 ? Theme.errorInk : Theme.successInk)
            if let empty = review.movedEmpty {
                Text(empty).ff(13).foregroundStyle(Theme.successInk)
            }
            ForEach(Array(review.movedGroups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title).ff(15, bold: true)
                    Text(group.badge).ff(14, bold: true).foregroundStyle(Theme.errorInk)
                    ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                        Text(line).ff(13).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.top, 8)
            }
            if let reprimand = review.reprimand {
                Text(reprimand)
                    .ff(15, bold: true)
                    .foregroundStyle(Theme.errorInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 9)
            }
        }
        .padding(.top, 2)
    }

    private var tomorrow: some View {
        let denom = Double(max(1, max(review.tomorrowLoad, review.tomorrowCapacity)))
        let loadColor = review.tomorrowOver ? TodayPalette.hex("#D36B74") : TodayPalette.hex("#57A97D")
        return VStack(alignment: .leading, spacing: 4) {
            Text(review.tomorrowHeading).ff(20, bold: true).padding(.top, 14)
            FocusCard {
                Text(review.tomorrowSummary)
                    .ff(15, bold: true)
                    .foregroundStyle(review.tomorrowOver ? Theme.errorInk : Theme.ink)
                Text("공부 가능 \(WorkloadPlan.duration(review.tomorrowCapacity))").ff(12).foregroundStyle(Theme.muted)
                Battery(level: Double(review.tomorrowCapacity) / denom, color: TodayPalette.hex("#73A9D6"), height: 10)
                    .padding(.top, 3)
                    .padding(.bottom, 6)
                Text("공부 예정 \(WorkloadPlan.duration(review.tomorrowLoad))").ff(12).foregroundStyle(Theme.muted)
                Battery(level: Double(review.tomorrowLoad) / denom, color: loadColor, height: 10)
                    .padding(.top, 3)
                    .padding(.bottom, 6)
                ForEach(Array(review.blockLines.enumerated()), id: \.offset) { _, line in
                    Text(line).ff(12).foregroundStyle(Theme.muted)
                }
                ForEach(Array(review.entryLines.enumerated()), id: \.offset) { _, line in
                    Text(line).ff(13)
                }
                if let empty = review.tomorrowEmpty {
                    Text(empty).ff(13).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private var urgent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(review.urgentHeading).ff(18, bold: true).padding(.top, 14)
            ForEach(Array(review.urgent.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.headline).ff(14, bold: true).foregroundStyle(Theme.errorInk).fixedSize(horizontal: false, vertical: true)
                    Text(row.detail).ff(12).foregroundStyle(Theme.muted)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            }
            if let empty = review.urgentEmpty {
                Text(empty).ff(13).foregroundStyle(Theme.muted)
            }
        }
    }

    private func cancel() {
        let target = review.today
        let m = model
        let center = dialogs
        m.run({ options in m.undoDayClose(target, options: options) }, onFinish: { result in
            if result.succeeded {
                center.close()
            }
        })
    }
}

// MARK: - 완료 기록 (§3.3, 520 wide)

struct CompletionHistoryDialog: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let all = model.tasks
        let completed = all.filter { $0.isCompleted }
        let today = model.todayStudyDay
        let todayCount = completed.filter { t in t.completedAt.map { StudyTime.studyDay($0) == today } ?? false }.count
        let weekStart = today.addingDays(-6)
        let weekCount = completed.filter { t in t.completedAt.map { StudyTime.studyDay($0) >= weekStart } ?? false }.count
        let sessions = all.reduce(0) { $0 + $1.focusSessions } + model.prefs.freeFocusSessions
        let ratio = all.isEmpty ? 0 : Double(completed.count) / Double(all.count)
        DialogFrame("완료 기록", width: 520) {
            Text("오늘 \(todayCount)개 · 최근 7일 \(weekCount)개 완료").ff(20, bold: true)
            Text("전체 완료 \(completed.count)/\(all.count) · 집중 세션 \(sessions)회").ff(14).foregroundStyle(Theme.muted)
            Battery(level: ratio, color: TodayPalette.hex("#65B99A"), height: 10, fromRight: true)
                .padding(.top, 8)
                .padding(.bottom, 10)
            ForEach(CompletionHistoryDialog.ordered(completed)) { task in
                CompletionHistoryCard(task: task)
            }
            if completed.isEmpty {
                Text("완료된 할 일이 없습니다.").ff(14).foregroundStyle(Theme.muted)
            }
        }
    }

    /// Newest completion first; tasks without a time last (OrderByDescending, null smallest).
    static func ordered(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.enumerated().sorted { x, y in
            let a = x.element.completedAt ?? .distantPast
            let b = y.element.completedAt ?? .distantPast
            if a != b { return a > b }
            return x.offset < y.offset
        }.map { $0.element }
    }
}

struct CompletionHistoryCard: View {
    var task: TaskItem

    var body: some View {
        let when = task.completedAt.map { Fmt.monthDayTime.string(from: $0) } ?? "기존 완료 기록 (시각 없음)"
        VStack(alignment: .leading, spacing: 2) {
            Text(task.title).ff(15, bold: true).fixedSize(horizontal: false, vertical: true)
            Text(task.effectiveKind + " · " + when).ff(12).foregroundStyle(Theme.ink(task.effectiveKind))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.top, 4)
    }
}

// MARK: - History (결산 기록, manager §7)

struct ReviewHistoryDialog: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @State private var page = 0

    private var results: [FocusDayResult] {
        model.prefs.dayResults.enumerated().sorted { x, y in
            if x.element.day != y.element.day { return x.element.day > y.element.day }
            return x.offset < y.offset
        }.map { $0.element }
    }

    var body: some View {
        let list = results
        let pages = TodayPaging.pages(list.count, 10)
        let current = TodayPaging.clamp(page, list.count, 10)
        let visible = TodayPaging.slice(list, current, 10)
        DialogFrame("History") {
            Button("완료 기록 보기") { dialogs.open(.completionHistory) }
                .focusButton()
                .padding(.bottom, 4)
            ForEach(Array(visible.enumerated()), id: \.offset) { _, result in
                Button(label(result)) { open(result) }
                    .focusButton()
            }
            Pager(page: Binding(get: { current }, set: { page = $0 }), pages: pages, count: list.count)
            if list.isEmpty {
                Text("공부 마감 시 일일 결과가 저장됩니다.").ff(14).foregroundStyle(Theme.muted)
            }
        }
    }

    private func label(_ r: FocusDayResult) -> String {
        let grade = r.actual == 0 && r.total == 0 ? "자료 없음" : "\(FocusMetrics.grade(r.score)) · \(r.score)점"
        let suffix = r.scoreVersion < 3 ? " (이전 실측)" : ""
        return "\(Fmt.md.string(from: r.day))   \(grade)   \(WorkloadPlan.duration(r.actual))\(suffix)"
    }

    private func open(_ r: FocusDayResult) {
        let ui = TodayUIState.shared
        let day = r.day.startOfDay
        ui.reviewDate = day
        if model.page != .review {
            ui.pendingReviewDate = day
        }
        model.page = .review
        dialogs.close()
    }
}

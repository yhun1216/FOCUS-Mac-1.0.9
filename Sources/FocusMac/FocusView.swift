import SwiftUI
import FocusCore

// 집중 세션 page (Windows manager §6, ManagerDashboard.Study BuildFocus):
// two equal columns (집중 타이머 / 최근 공부 기록), then 과목별 공부 기록.

struct FocusView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared
    @State private var deleting: FocusRecord?
    @State private var confirmPreserve = false
    @State private var stopwatch = false
    @State private var minutes = "25"
    @State private var subject = ""
    @State private var target = ""
    @State private var startError = ""

    var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        timerCard
                            .frame(maxWidth: .infinity, alignment: .top)
                            .questTarget("focus.timer")
                        recordsCard
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                    CourseClockCard()
                    FocusSubjectRecords(width: geo.size.width)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.bottom, 12)
            }
        }
        .alert("공부 기록", isPresented: deleteBinding, presenting: deleting) { record in
            Button("예") { model.deleteFocusRecord(record.id) }
            Button("아니요", role: .cancel) {}
        } message: { _ in
            Text("이 기록을 삭제할까요?")
        }
        .alert("복구 파일 보존", isPresented: $confirmPreserve) {
            Button("예") { preserve() }
            Button("아니요", role: .cancel) {}
        } message: {
            Text("복구 파일은 별도 이름으로 보존하고 자동 복구 보류를 해제할까요? 이 기록은 직접 확인하거나 수동으로 추가할 때까지 공부 합계에 반영되지 않습니다.")
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { shown in
            if !shown { deleting = nil }
        })
    }

    // MARK: 집중 타이머

    private var timerCard: some View {
        FocusCard("집중 타이머 · 스톱워치") {
            if !model.focusActive { inlineControls }
            Text(model.focusLabel).ff(13).foregroundStyle(Theme.muted)
            Text(model.focusCountdown)
                .font(.system(size: 48, weight: .medium, design: .rounded))
                .monospacedDigit()
            Battery(level: model.focusProgress, color: Theme.accent, height: 5)
                .padding(.top, 8)
                .padding(.bottom, 7)
            HStack(spacing: 6) {
                if !model.focusActive { Button("시작") { startInline() }.focusButton(.primary) }
                Button(model.focus?.isPaused == true ? "재개" : "일시정지") {
                    if model.focus?.isPaused == true {
                        model.resumeFocus()
                    } else {
                        model.pauseFocus()
                    }
                }
                .focusButton().disabled(!model.focusActive || model.focus?.onBreak == true)
                Button(model.focus?.onBreak == true ? "휴식 건너뛰기" : "종료") { model.stopFocus() }
                    .focusButton().disabled(!model.focusActive)
            }
            if !startError.isEmpty { Text(startError).ff(12).foregroundStyle(Theme.errorInk) }
            if !model.focusRecoveryStatus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(model.focusRecoveryStatus)
                    .ff(12)
                    .foregroundStyle(Theme.errorInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                HStack(spacing: 6) {
                    Button("보류 기록 복구 재시도") { model.retryFocusRecovery() }
                        .focusButton()
                    Button("원본 보존 후 보류 해제") { confirmPreserve = true }
                        .focusButton()
                }
            }
        }
    }

    private var targets: [(key: String, task: TaskItem, step: TaskStep?, name: String)] {
        model.activeTasks.filter { $0.countsAsStudy && !$0.isCompleted && (subject.isEmpty || $0.subject == subject) }.flatMap { task in
            [(key: task.id, task: task, step: nil as TaskStep?, name: task.title)] +
            task.steps.filter { $0.effectiveProgress < 100 }.map {
                (key: task.id + "|" + $0.id, task: task, step: Optional($0), name: task.title + " · " + $0.title)
            }
        }
    }
    private var inlineControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $stopwatch) {
                Text("타이머").tag(false)
                Text("스톱워치").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Picker("과목", selection: $subject) {
                Text("전체 과목").tag("")
                ForEach(Array(Set(model.activeTasks.map(\.subject).filter { !$0.isEmpty })).sorted(), id: \.self) { Text($0).tag($0) }
            }.onChange(of: subject) { _, _ in target = "" }
            Picker("공부할 일정", selection: $target) {
                Text("자유 집중").tag("")
                ForEach(targets.map { $0.key }, id: \.self) { key in
                    Text(targets.first(where: { $0.key == key })?.name ?? key).tag(key)
                }
            }
            if !stopwatch {
                HStack {
                    ForEach([25,45,60], id: \.self) { m in Button("\(m)분") { minutes = String(m) }.focusButton() }
                    TextField("직접 입력", text: $minutes).textFieldStyle(.roundedBorder).frame(width: 75)
                }
            }
        }.onAppear {
            stopwatch = model.prefs.lastFocusStopwatch
            minutes = String(model.prefs.focusMinutes)
            let previous = model.prefs.lastFocusTarget
            if targets.contains(where: { $0.key == previous }) { target = previous }
        }
    }
    private func startInline() {
        guard stopwatch || (Int(minutes).map { (1...120).contains($0) } ?? false) else { startError = "1~120분을 입력하세요."; return }
        let selected = targets.first { $0.key == target }
        if !target.isEmpty && selected == nil { startError = "일정을 다시 선택하세요."; return }
        let r = model.startFocus(taskId: selected?.task.id, stepId: selected?.step?.id, stopwatch: stopwatch, duration: Int(minutes))
        startError = r.succeeded ? "" : r.message
        if r.succeeded {
            let old = model.prefs
            model.prefs.lastFocusTarget = target
            model.prefs.lastFocusStopwatch = stopwatch
            if !stopwatch, let m = Int(minutes) { model.prefs.focusMinutes = m }
            if let error = model.savePrefsQuietly() { model.prefs = old; startError = error }
        }
    }

    private func preserve() {
        let r = model.preserveFocusRecovery()
        if !r.message.isEmpty { model.notify(r.message) }
    }

    // MARK: 최근 공부 기록

    private var recordsCard: some View {
        let records = model.prefs.focusRecords.sorted { $0.start > $1.start }
        return FocusCard {
            HStack(alignment: .center) {
                Text("최근 공부 기록").ff(18, bold: true)
                Spacer()
                Button("+ 공부 기록 추가") { dialogs.open(.focusRecord(recordId: nil)) }
                    .focusButton(.primary)
            }
            .padding(.bottom, 6)
            ForEach(Array(records.prefix(5))) { record in
                recordRow(record)
            }
            if records.isEmpty {
                Text("새 집중 세션 또는 오프라인 기록부터 표시됩니다.").ff(14).foregroundStyle(Theme.muted)
            }
        }
    }

    private func recordRow(_ record: FocusRecord) -> some View {
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "공부" : record.title
        let minutes = Int((record.end.timeIntervalSince(record.start) / 60).rounded(.down))
        let span = Fmt.monthDayTime.string(from: record.start) + " – " + Fmt.monthDayTime.string(from: record.end)
        let source = record.manual ? " · 수동" : " · 타이머"
        let detail = span + " · " + WorkloadPlan.duration(minutes) + source
        return HStack(alignment: .center, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).ff(14, bold: true).lineLimit(1)
                Text(detail).ff(12).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 6)
            FocusLink("수정") { dialogs.open(.focusRecord(recordId: record.id)) }
            FocusLink("삭제") { deleting = record }
        }
        .padding(.bottom, 6)
    }
}

/// 과목별 공부 기록 (BuildSubjectFocusRecords).
struct FocusSubjectRecords: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @ObservedObject private var ui = TodayUIState.shared
    var width: CGFloat

    private struct Tile: Identifiable {
        var id: String
        var minutes: Int
    }

    private var tiles: [Tile] {
        let bounds = FocusRecordGroups.bounds(model.prefs.focusRecords, model.now, ui.recordPeriod)
        let groups = FocusRecordGroups.summaries(model.prefs.focusRecords, bounds.start, bounds.end)
        return groups.map { Tile(id: $0.subject, minutes: $0.minutes) }
    }

    var body: some View {
        let list = tiles
        FocusCard("과목별 공부 기록") {
            HStack(spacing: 6) {
                period("오늘", .today)
                period("이번 주", .week)
                period("전체", .all)
            }
            .padding(.bottom, 4)
            TodayCardGrid(items: list, columns: TodayPaging.columns(width - 24)) { tile in
                tileView(tile)
            }
            if list.isEmpty {
                Text("선택한 기간의 기록 없음").ff(14).foregroundStyle(Theme.muted)
            }
        }
    }

    private func period(_ title: String, _ value: FocusRecordGroups.Period) -> some View {
        Button(title) { ui.recordPeriod = value }
            .focusButton(ui.recordPeriod == value ? .primary : .normal)
    }

    private func tileView(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(tile.id) { dialogs.open(.subjectHistory(subject: tile.id)) }
                .focusButton()
            AddLine(label: "총 공부시간", value: WorkloadPlan.duration(tile.minutes))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75).allowsHitTesting(false))
    }
}

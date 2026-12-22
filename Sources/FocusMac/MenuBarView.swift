import SwiftUI
import FocusCore

// FOCUS Mac 1.0.9 — the menu bar as the Mac's status strip (Windows StatusStripWindow).
// One line that changes with the state, and a click-open window that works like the widget.

struct MenuBarSummary {
    var line: String
    var next: TodayTimelineRow?
    var nextStart: Date?
    var nextEnd: Date?
    var open: [TodayTimelineRow]
    var done: Int
    var total: Int
    var risk: Int
}

@MainActor
extension AppModel {
    /// Rows, next plan and the menu bar line, from the same data as the Today page.
    func menuBarSummary() -> MenuBarSummary {
        let current = now
        let rows = todayTimelineRows(current)
        let open = rows.filter { !$0.done }
        let counts = todayCounts()
        var next: TodayTimelineRow?
        var nextStart: Date?
        var nextEnd: Date?
        for row in open where !row.official {
            let times = StudyTime.times(row.task, row.step)
            guard let a = times.0, let b = times.1 else { continue }
            let start = row.day.startOfDay.adding(seconds: a)
            let end = StudyTime.endAt(row.day, a, b)
            if end <= current { continue }
            if nextStart == nil || start < nextStart! {
                next = row
                nextStart = start
                nextEnd = end
            }
        }
        let risk = menuRiskCount()
        let compact = prefs.menuCompact
        let count = "\(counts.done)/\(counts.total)"
        var line: String
        if focusActive {
            let bar = MenuBarText.cells(focusProgress)
            let title = MenuBarText.short(focusTarget, 8)
            line = compact ? "◷ \(focusCountdown)" : MenuBarText.fit(["◷ \(focusCountdown) \(bar) \(title)", "◷ \(focusCountdown) \(bar)", "◷ \(focusCountdown)"])
        } else if compact {
            line = (risk > 0 ? "⚠ " : "") + "F \(count)"
        } else {
            var candidates: [String] = []
            if let row = next, let start = nextStart, let end = nextEnd {
                let icon = row.task.effectiveKind == TaskKinds.exam ? "📝" : row.task.effectiveKind == TaskKinds.study ? "●" : "📌"
                let title = MenuBarText.short(row.step?.title ?? row.task.title)
                if start <= current {
                    candidates.append("▶ \(title) · 남은 \(MenuBarText.until(end.timeIntervalSince(current)))")
                } else {
                    candidates.append("\(icon) \(Fmt.time.string(from: start)) \(title) · \(MenuBarText.until(start.timeIntervalSince(current)))")
                }
                candidates.append("\(icon) \(Fmt.time.string(from: start)) · \(MenuBarText.until(max(0, start.timeIntervalSince(current))))")
            }
            if risk > 0 {
                candidates.insert("● 할 일 \(count) · ⚠ 마감 \(risk)", at: 0)
            }
            candidates.append("할 일 \(count)")
            candidates.append("F \(count)")
            line = MenuBarText.fit(candidates)
        }
        return MenuBarSummary(line: line, next: next, nextStart: nextStart, nextEnd: nextEnd, open: open,
                              done: counts.done, total: counts.total, risk: risk)
    }

    /// Deadline risks (level 3) — computed at most once a minute, the risk check is not free.
    func menuRiskCount() -> Int {
        let minute = Int(now.timeIntervalSince1970 / 60)
        if let cached = menuRiskCache, cached.minute == minute { return cached.count }
        let count = planningRiskCounts().critical
        menuRiskCache = (minute, count)
        return count
    }
}

/// The text in the menu bar. Course-registration clock wins when it is on.
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.prefs.courseClockEnabled {
                CourseClockLabel(offset: model.prefs.courseClockOffsetMs)
            } else {
                Text(model.menuBarSummary().line)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
            }
        }
        .onAppear {
            shell.install(model: model, dialogs: dialogs, openWindow: openWindow)
        }
    }
}

/// Click-open window: today's progress, the next plan, today's items, the focus timer and shortcuts.
struct MenuBarWidget: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @EnvironmentObject var shell: ShellState

    var body: some View {
        let s = model.menuBarSummary()
        VStack(alignment: .leading, spacing: 8) {
            header(s)
            if let next = s.next, let start = s.nextStart, let end = s.nextEnd {
                nextCard(next, start, end)
            }
            rows(s)
            timer(s)
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
        .background(.regularMaterial)
        .modifier(ActionPromptHost())
    }

    private func header(_ s: MenuBarSummary) -> some View {
        let studied = StudyJournal.credited(model.tasks, model.todayStudyDay)
        let goal = model.prefs.goalFor(model.todayStudyDay)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.widgetDate.string(from: model.now)).font(MacAppearance.controlFont(12)).foregroundStyle(Theme.muted)
                    Text("오늘 할 일 \(s.done)/\(s.total)").ff(17, bold: true).foregroundStyle(Theme.ink)
                }
                Spacer()
                Text("공부 \(WorkloadPlan.duration(studied)) / \(WorkloadPlan.duration(goal))")
                    .font(MacAppearance.controlFont(12)).foregroundStyle(Theme.muted)
            }
            Battery(level: s.total > 0 ? Double(s.done) / Double(s.total) : 0, color: Theme.tone(.green), height: 6)
            if s.risk > 0 {
                Button {
                    shell.navigate(.today)
                } label: {
                    Label("마감 위험 \(s.risk)개 · 마감 위험도 보기", systemImage: "exclamationmark.triangle.fill")
                        .font(MacAppearance.controlFont(12, strong: true))
                        .foregroundStyle(Theme.errorInk)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func nextCard(_ row: TodayTimelineRow, _ start: Date, _ end: Date) -> some View {
        let running = start <= model.now
        return VStack(alignment: .leading, spacing: 2) {
            Text(running ? "지금 · 남은 \(WorkloadPlan.duration(Int(end.timeIntervalSince(model.now) / 60)))"
                         : "다음 · \(WorkloadPlan.duration(Int((start.timeIntervalSince(model.now) / 60).rounded(.up)))) 후")
                .ff(11.5).foregroundStyle(Theme.muted)
            Text(row.title).ff(14, bold: true).foregroundStyle(Theme.ink).lineLimit(1)
            Text("\(Fmt.time.string(from: start))–\(Fmt.time.string(from: end))" + (row.task.subject.isEmpty ? "" : " · \(row.task.subject)"))
                .ff(12).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.section(row.task.countsAsStudy ? row.task.effectiveKind : TaskKinds.life),
                    in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.ink(row.task.effectiveKind)).frame(width: 3).padding(.vertical, 6)
        }
        .contentShape(Rectangle())
        .onTapGesture { dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id)) }
    }

    @ViewBuilder
    private func rows(_ s: MenuBarSummary) -> some View {
        let shown = Array(s.open.prefix(5))
        if shown.isEmpty {
            Text(s.total > 0 ? "오늘 할 일을 다 끝냈어요." : "오늘 예정된 일정이 없어요.")
                .ff(13).foregroundStyle(Theme.muted).padding(.vertical, 4)
        } else {
            VStack(spacing: 5) {
                ForEach(shown) { row in
                    MenuBarRow(row: row)
                }
                if s.open.count > shown.count {
                    Button("+\(s.open.count - shown.count)개 · 오늘 화면에서 모두 보기") { shell.navigate(.today) }
                        .buttonStyle(.plain)
                        .font(MacAppearance.controlFont(12))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func timer(_ s: MenuBarSummary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.focusActive ? model.focusLabel : "집중 타이머").ff(11.5).foregroundStyle(Theme.muted).lineLimit(1)
                Text(model.focusCountdown)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
            Spacer()
            if model.focusActive {
                if model.focus?.pausedRemaining != nil {
                    Button("▶ 재개") { model.resumeFocus() }.focusButton(.primary, size: 12.5, compact: true)
                } else if model.focus?.pomodoro == true && model.focus?.onBreak == false {
                    Button("일시정지") { model.pauseFocus() }.focusButton(size: 12.5, compact: true)
                }
                Button("종료") { model.stopFocus() }.focusButton(.burgundy, size: 12.5, compact: true)
            } else {
                Button("▶ 집중 시작") {
                    let r = model.startFocus(taskId: s.next?.task.id, stepId: s.next?.step?.id)
                    if case .failed(let message) = r { model.notify(message) }
                }
                .focusButton(.primary, size: 12.5, compact: true)
                Button { dialogs.open(.focusTimer) } label: { Image(systemName: "timer") }
                    .focusButton(size: 12.5, compact: true)
                    .help("집중 타이머 · 스톱워치")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75))
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button("관리 창 열기") { shell.showManager() }.focusButton(size: 12.5, compact: true)
            Button(model.prefs.nightFor(model.todayStudyDay) == nil ? "🌙 밤샘" : "🌙 밤샘 중") { shell.navigate(.today) }
                .focusButton(size: 12.5, compact: true)
            Button(model.todayClosed ? "오늘 결산 보기" : "오늘 공부 종료") { model.beginEndStudy(dialogs) }
                .focusButton(.burgundy, size: 12.5, compact: true)
            Spacer()
            Menu {
                Button("일정 추가") { dialogs.open(.add(kind: nil, day: nil)) }
                Button("위젯 보기") { shell.showWidget() }
                Button(model.prefs.menuCompact ? "메뉴 막대 길게 표시" : "메뉴 막대 짧게 표시") {
                    model.prefs.menuCompact.toggle()
                    _ = model.savePrefsQuietly()
                }
                Button("설정…") { shell.openSettings() }
                Divider()
                Button("프로그램 종료") { shell.quit() }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

/// One of today's items: check, title, D-day / time chip, remaining battery.
private struct MenuBarRow: View {
    var row: TodayTimelineRow
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter

    var body: some View {
        let kind = row.task.countsAsStudy ? row.task.effectiveKind : TaskKinds.life
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.ink(kind)).frame(width: 3, height: 20)
            Button {
                toggle()
            } label: {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.muted, lineWidth: 1.5)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help(row.official ? "완료로 표시" : "다 했어요")
            Text(row.title).ff(13, bold: true).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Text(chip)
                .ff(11, bold: true)
                .foregroundStyle(Theme.ink(kind))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Theme.section(kind), in: Capsule())
            Battery(level: Double(100 - row.progress) / 100, color: Theme.tone(Display.urgency(days: WorkloadPlan.cutoff(row.task).timeIntervalSince(model.now) / 86400)), height: 6)
                .frame(width: 34)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75))
        .contentShape(Rectangle())
        .onTapGesture {
            if row.official {
                dialogs.open(.details(request: EditRequest(task: row.task, isNew: false), focusPlans: false))
            } else {
                dialogs.open(.progress(taskId: row.task.id, stepId: row.step?.id))
            }
        }
    }

    private var chip: String {
        if row.official {
            let cutoff = WorkloadPlan.cutoff(row.task)
            let days = Calendar.current.dateComponents([.day], from: model.now.startOfDay, to: cutoff.startOfDay).day ?? 0
            return days <= 0 ? "오늘 \(Fmt.time.string(from: cutoff))" : "D-\(days)"
        }
        let slot = StudyTime.times(row.task, row.step)
        let range = StudyTime.range(slot.0, slot.1)
        return range.isEmpty ? "시간 미정" : range
    }

    private func toggle() {
        let r = row
        let m = model
        if let step = r.step {
            m.run({ options in m.setStepCompleted(r.task.id, step.id, true, options: options) })
        } else if r.official || r.task.effectiveKind == TaskKinds.study {
            m.run({ options in m.setCompleted(r.task.id, true, options: options) })
        } else {
            m.run({ options in m.setParentPlanCompleted(r.task.id, true, day: r.day, options: options) })
        }
    }
}

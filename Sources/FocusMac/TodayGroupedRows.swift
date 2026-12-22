import SwiftUI
import FocusCore

struct TodayGroupedRows: View {
    var rows: [TodayTimelineRow]
    var columns: Int
    var now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var dialogs: DialogCenter
    @AppStorage("focus.today.folded.overdue") private var overdueFolded = false
    @AppStorage("focus.today.folded.missed") private var missedFolded = false
    @AppStorage("focus.today.folded.upcoming") private var upcomingFolded = false
    @AppStorage("focus.today.folded.done") private var doneFolded = true
    var body: some View {
        let open = rows.filter { !$0.done }
        let overdue = open.filter { $0.official && $0.sort < now }
        let missed = open.filter { !$0.official && $0.sort < now && ended($0) }
        let excluded = Set((overdue + missed).map(\.id))
        VStack(alignment: .leading, spacing: 8) {
            group("기한 초과", overdue, $overdueFolded, Theme.errorInk)
            group("지난 계획", missed, $missedFolded, Theme.advisoryInk)
            group("예정 · 진행 중", open.filter { !excluded.contains($0.id) }, $upcomingFolded, Theme.ink)
            group("완료", rows.filter(\.done), $doneFolded, Theme.successInk)
        }
    }
    private func ended(_ row: TodayTimelineRow) -> Bool {
        let times = StudyTime.times(row.task, row.step)
        guard let a = times.0, let b = times.1 else { return false }
        return StudyTime.endAt(row.day, a, b) <= now
    }
    @ViewBuilder private func group(_ name: String, _ items: [TodayTimelineRow], _ folded: Binding<Bool>, _ color: Color) -> some View {
        if !items.isEmpty {
            Button { folded.wrappedValue.toggle() } label: {
                HStack {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(folded.wrappedValue ? 0 : 90))
                        .animation(MacAppearance.motion(reduceMotion), value: folded.wrappedValue)
                    Text("\(name)  \(items.count)").ff(14, bold: true)
                    Spacer()
                }.foregroundStyle(color)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                // Windows 1.7.0: missed plans go back into free time through the seat planner.
                let keys = Set(items.filter { !$0.official && $0.task.countsAsStudy }.map { ScheduleConflicts.key($0.task.id, $0.step?.id) })
                if name == "지난 계획" && !keys.isEmpty {
                    Button("빈 시간에 다시 배치") { dialogs.openReplan(keys, model: model) }
                        .focusButton(size: 12, compact: true)
                        .help("이번 주·다음 주 빈 시간에 다시 배치하는 미리보기를 엽니다.")
                }
            }
            if !folded.wrappedValue {
                TodayCardGrid(items: items, columns: columns) { row in TodayTimelineCard(row: row) }
                    .modifier(MacPageEntrance())
            }
        }
    }
}

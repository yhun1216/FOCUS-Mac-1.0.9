import SwiftUI
import FocusCore

struct NightStudyView: View {
    @EnvironmentObject var model: AppModel
    var from: Date
    var to: Date
    var onlyWhenFrequent = false
    var body: some View {
        let nights = NightStudy.detect(model.prefs.focusRecords, from: from, to: to)
        let planned = model.prefs.allNighters.filter { $0.day >= from.startOfDay && $0.day <= to.startOfDay }
        let count = Set(nights.map(\.day) + planned.map(\.day)).count
        if !onlyWhenFrequent || count >= 2 {
            FocusCard("수면 · 늦은 공부") {
                Text("늦은 공부 · 밤샘 설정 \(count)일").ff(15, bold: true)
                if count >= 2 {
                    Text("늦게까지 공부한 날이 반복돼요. 다음 날 일정에 충분한 휴식 시간을 확보해 보세요.").ff(12).foregroundStyle(Theme.muted)
                }
                ForEach(Array(planned.suffix(7))) { record in
                    HStack {
                        Text(Fmt.md.string(from: record.day)).ff(12)
                        Text("예정 취침 " + Fmt.time.string(from: record.bedtime)).ff(12)
                        Spacer()
                        if let wake = record.wake ?? record.originalWake, wake > record.bedtime { Text("예정 수면 " + WorkloadPlan.duration(Int(wake.timeIntervalSince(record.bedtime)/60))).ff(12) }
                    }
                }
                ForEach(Array(nights.filter { n in !planned.contains { $0.day == n.day } }.suffix(7))) { night in
                    let next = night.day.addingDays(1)
                    HStack {
                        Text(Fmt.md.string(from: night.day)).ff(12)
                        Text("마지막 공부 " + Fmt.time.string(from: night.lastEnd)).ff(12).foregroundStyle(Theme.muted)
                        Spacer()
                        if next <= StudyTime.studyDay(model.now) {
                            Text("다음 날 " + WorkloadPlan.duration(StudyJournal.credited(model.tasks, next))).ff(12)
                        }
                    }
                }
                Text("집중 기록을 기준으로 한 분석이에요. 실제 취침·수면 시간은 알 수 없어요.").ff(11).foregroundStyle(Theme.muted)
            }
        }
    }
}

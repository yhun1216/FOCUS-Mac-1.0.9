import SwiftUI
import FocusCore

struct WeekdayGoalView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: String] = [:]
    @State private var error = ""
    private let days = ["일", "월", "화", "수", "목", "금", "토"]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("요일별 공부 목표").ff(20, bold: true)
            Text("비워 두면 기본 목표 \(WorkloadPlan.duration(model.prefs.dailyGoalMinutes))를 사용합니다.").ff(12).foregroundStyle(Theme.muted)
            ForEach([1,2,3,4,5,6,0], id: \.self) { i in
                let key = Preferences.weekdayKeys[i]
                HStack {
                    Text(days[i] + "요일").ff(14).frame(width: 60, alignment: .leading)
                    TextField("기본값", text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })).frame(width: 100)
                    Text("분").ff(12)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Theme.errorInk) }
            HStack { Button("취소") { dismiss() }; Spacer(); Button("저장") { save() }.focusButton(.primary) }
        }.padding(24).frame(width: 360)
        .onAppear { values = model.prefs.weekdayGoals.mapValues { String($0) } }
    }
    private func save() {
        var goals: [String: Int] = [:]
        for (day, value) in values {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { continue }
            guard let n = Int(v), (1...1440).contains(n) else { error = "목표를 1~1440분으로 입력하세요."; return }
            goals[day] = n
        }
        let previous = model.prefs
        model.prefs.weekdayGoals = goals
        if let e = model.savePrefsQuietly() { model.prefs = previous; error = e; return }
        dismiss()
    }
}

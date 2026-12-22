import SwiftUI
import FocusCore

// FOCUS Mac 1.0.9 — Windows 1.7.4 caring cards about sleep / late nights (NightCare.cs).
// Each view shows nothing when there is nothing worth saying
// (sleep > 5h and late nights are not frequent).
struct NightCareCard<Extra: View>: View {
    var care: NightCare.Care
    @ViewBuilder var extra: Extra

    var body: some View {
        FocusCard {
            Text("💤 수면 · 밤샘").ff(12, bold: true).foregroundStyle(Theme.muted)
            Text(care.title).ff(15, bold: true).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !care.body.isEmpty {
                Text(care.body).ff(13).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
            if let detail = care.detail {
                Text(detail)
                    .ff(12.5)
                    .foregroundStyle(care.level >= 2 ? Theme.soonInk : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(care.level >= 2 ? Theme.soonSurface : Theme.nowSurface,
                                in: RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
                    .padding(.top, 2)
            }
        }
    }
}

/// 오늘 브리핑: about last night.
struct NightCareMorning: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let today = model.todayStudyDay
        let nights = NightCare.nights(model.prefs, from: today.addingDays(-8), to: today)
        if let care = NightCare.morning(nights, today) {
            NightCareCard(care: care) { EmptyView() }
        }
    }
}

/// 오늘 공부 종료 · 내일 브리핑: the last 7 days as squares.
struct NightCareEvening: View {
    @EnvironmentObject var model: AppModel
    var today: Date

    var body: some View {
        let nights = NightCare.nights(model.prefs, from: today.addingDays(-30), to: today)
        let tasks = model.tasks
        let recovery = NightCare.nextDay(nights, from: today.addingDays(-29), to: today, today: today.addingDays(1)) {
            StudyJournal.credited(tasks, $0)
        }
        if let care = NightCare.evening(nights, today, recovery) {
            NightCareCard(care: care) { NightDots(nights: nights, today: today) }
        }
    }
}

/// 성과 분석: the selected period, with next-day study bars.
struct NightCarePeriod: View {
    @EnvironmentObject var model: AppModel
    var from: Date
    var to: Date

    var body: some View {
        let nights = NightCare.nights(model.prefs, from: from.addingDays(-1), to: to)
        let tasks = model.tasks
        let recovery = NightCare.nextDay(nights, from: from, to: to, today: model.todayStudyDay) {
            StudyJournal.credited(tasks, $0)
        }
        let eves = NightCare.examEves(nights, tasks, from: from, to: to)
        if let care = NightCare.period(nights, from: from, to: to, recovery: recovery, examEves: eves) {
            NightCareCard(care: care) {
                if let recovery { NightRecoveryBars(recovery: recovery) }
            }
        }
    }
}

/// Seven squares (oldest → today); filled = a late night.
private struct NightDots: View {
    var nights: [NightRecord]
    var today: Date

    var body: some View {
        let days = Set(NightCare.between(nights, today.addingDays(-6), today).map { $0.day.startOfDay })
        HStack(spacing: 6) {
            ForEach(Array((0...6).reversed()), id: \.self) { i in
                let day = today.startOfDay.addingDays(-i)
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(days.contains(day) ? Theme.nightInk : Theme.line)
                        .frame(width: 18, height: 18)
                        .help(Fmt.md.string(from: day) + (days.contains(day) ? " · 밤샘" : ""))
                    Text(StudyAvailability.dayLabel(day.dotNetWeekday)).ff(10).foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.top, 4)
    }
}

/// Study time on the day after a late night vs usual days.
private struct NightRecoveryBars: View {
    var recovery: NightCare.Recovery

    var body: some View {
        let top = Double(max(1, max(recovery.afterNight, recovery.usual)))
        VStack(alignment: .leading, spacing: 6) {
            row("밤샘 다음 날 평균 공부", recovery.afterNight, Theme.tone(.orange), top)
            row("평소 하루 평균 공부", recovery.usual, Theme.tone(.green), top)
        }
        .padding(.top, 4)
    }

    private func row(_ label: String, _ minutes: Int, _ color: Color, _ top: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).ff(12).foregroundStyle(Theme.muted)
                Spacer()
                Text(WorkloadPlan.duration(minutes)).ff(12, bold: true).foregroundStyle(color)
            }
            Battery(level: Double(minutes) / top, color: color, height: 6)
        }
    }
}

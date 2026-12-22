import SwiftUI
import AppKit
import FocusCore

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    /// Light/dark pair, following the Windows FOCUS theme tokens.
    static func focus(dark: UInt32, light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }
}

/// Colors from the Windows FOCUS theme (Theme.cs), shown with macOS materials and system fonts.
enum Theme {
    // Kind accents (timetable borders: readable as dots, badges and bars in both modes)
    static let study = Color.focus(dark: 0x7DB596, light: 0x6FA383)
    static let exam = Color.focus(dark: 0xBF85B0, light: 0xB56FA2)
    static let assignment = Color.focus(dark: 0xCDA458, light: 0xCFA24A)
    static let project = Color.focus(dark: 0x8597DA, light: 0x7C8FD0)
    static let life = Color.secondary
    static let unavailable = Color.focus(dark: 0x9FABB9, light: 0x768596)

    // Kind ink (text on tinted sections)
    static func ink(_ kind: String) -> Color {
        switch kind {
        case TaskKinds.exam: return Color.focus(dark: 0xE7A2D3, light: 0x8A2C72)
        case TaskKinds.assignment: return Color.focus(dark: 0xF2C66A, light: 0x966700)
        case TaskKinds.project: return Color.focus(dark: 0xA9B9F5, light: 0x3550A8)
        case TaskKinds.life: return Color.secondary
        default: return Color.focus(dark: 0x9ED9B3, light: 0x2F6B45)
        }
    }

    // Kind sections (tinted card backgrounds)
    static func section(_ kind: String) -> Color {
        switch kind {
        case TaskKinds.exam: return Color.focus(dark: 0x3A2834, light: 0xF3DDEC)
        case TaskKinds.assignment: return Color.focus(dark: 0x40361F, light: 0xFAEBC8)
        case TaskKinds.project: return Color.focus(dark: 0x2A3354, light: 0xE0E6F8)
        case TaskKinds.life: return Color.primary.opacity(0.05)
        default: return Color.focus(dark: 0x26392E, light: 0xE2F0E6)
        }
    }

    // Timetable blocks
    static func blockFill(_ kind: String, done: Bool) -> Color {
        switch kind {
        case TaskKinds.exam: return done ? Color.focus(dark: 0x382D36, light: 0xEEE6EC) : Color.focus(dark: 0x5E2D53, light: 0xF3DDEC)
        case TaskKinds.assignment: return done ? Color.focus(dark: 0x3B362C, light: 0xEFEBE2) : Color.focus(dark: 0x6B5220, light: 0xFAEBC8)
        case TaskKinds.project: return done ? Color.focus(dark: 0x2D3140, light: 0xE7E9F0) : Color.focus(dark: 0x33437A, light: 0xE0E6F8)
        case TaskKinds.life: return Color.primary.opacity(0.08)
        default: return done ? Color.focus(dark: 0x2B3830, light: 0xE8EEEA) : Color.focus(dark: 0x2F5A43, light: 0xE2F0E6)
        }
    }

    static func blockInk(_ kind: String) -> Color {
        switch kind {
        case TaskKinds.exam: return Color.focus(dark: 0xFFF0FA, light: 0x7B2766)
        case TaskKinds.assignment: return Color.focus(dark: 0xFFF7E6, light: 0x7A5400)
        case TaskKinds.project: return Color.focus(dark: 0xF0F3FF, light: 0x2F4796)
        case TaskKinds.life: return Color.primary
        default: return Color.focus(dark: 0xF0FAF3, light: 0x2B5E3E)
        }
    }

    static let blockedFill = Color.focus(dark: 0x3A3D42, light: 0xE6E6E6)
    static let blockedStroke = Color.focus(dark: 0x6B7078, light: 0xA8A8A8)

    // Windows 1.7 seat planner and night mode (Theme.cs)
    static let seatSurface = Color.focus(dark: 0x22382B, light: 0xEEF8F1)
    static let seatLine = Color.focus(dark: 0x5FAF7E, light: 0x6FA383)
    static let seatHover = Color.focus(dark: 0x2C4A37, light: 0xD6EEDF)
    static let starSurface = Color.focus(dark: 0x2F5A43, light: 0xBFE3CB)
    static let starLine = Color.focus(dark: 0x9ED9B3, light: 0x2F6B45)
    static let starInk = Color.focus(dark: 0xF0FAF3, light: 0x1F4A2E)
    static let nightInk = Color.focus(dark: 0xB4B8F5, light: 0x4B4F9E)
    static let nightSurface = Color.focus(dark: 0x2E3159, light: 0xD9DCF5)
    static let afterDeadline = Color.focus(dark: 0x5A2A2A, light: 0xF6DADA)
    static let nowSurface = Color.focus(dark: 0x22324F, light: 0xF2F6FF)
    static let soonSurface = Color.focus(dark: 0x45362A, light: 0xFCEEDD)
    static let soonInk = Color.focus(dark: 0xFFC48C, light: 0xA4561C)
    static let blockedInk = Color.focus(dark: 0xD6D8DB, light: 0x4A4A4A)

    // Surfaces and accents
    static let accent = Color.focus(dark: 0x84AAFF, light: 0x245CE1)
    static let accentInk = Color.focus(dark: 0x101828, light: 0xFFFFFF)
    /// ScheduleEndSurface (버건디): 오늘 공부 종료, 집중 기록 중
    static let burgundy = Color.focus(dark: 0x744B53, light: 0x81525B)
    static let cardFill = Color.focus(dark: 0x24262B, light: 0xFFFFFF)
    static let line = Color.focus(dark: 0x3E4148, light: 0xDADBD9)
    static let track = Color.focus(dark: 0x373E49, light: 0xE3E8F1)
    // Full Windows token set (Theme.cs)
    static let ink = Color.focus(dark: 0xF0F2F5, light: 0x161A20)
    static let muted = Color.focus(dark: 0xC0C7D1, light: 0x505A68)
    static let secondaryInk = Color.focus(dark: 0xC9CFD8, light: 0x424955)
    static let canvas = Color.focus(dark: 0x1B1C20, light: 0xFAF9F5)
    static let sectionFill = Color.focus(dark: 0x202227, light: 0xF5F5F2)
    static let managerSection = Color.focus(dark: 0x202227, light: 0xF5F5F2)
    static let field = Color.focus(dark: 0x2B2D33, light: 0xF2F3F3)
    static let buttonSurface = Color.focus(dark: 0x33363D, light: 0xEBEDEF)
    static let selected = Color.focus(dark: 0x26395E, light: 0xE7EEFF)
    static let hover = Color.focus(dark: 0x313B4D, light: 0xE9EFFB)
    static let hoverLine = Color.focus(dark: 0x7087B6, light: 0x7F98C7)
    static let errorInk = Color.focus(dark: 0xFF6B6B, light: 0xB91C1C)
    static let successInk = Color.focus(dark: 0x8AB0FF, light: 0x2452B7)
    static let advisoryInk = Color.focus(dark: 0xC4BADD, light: 0x62587A)
    static let riskAmber = Color.focus(dark: 0xF2CC61, light: 0x86600E)
    static let rail = Color.focus(dark: 0x202126, light: 0xF0F0ED)
    static let railActive = Color.focus(dark: 0x34445F, light: 0xDDE7F8)
    static let railInk = Color.focus(dark: 0xDDDFE4, light: 0x343943)
    static let railTitle = Color.focus(dark: 0xE7EEFF, light: 0x173B77)
    static let scheduleEndInk = Color.white
    static let scheduleAvailability = Color.focus(dark: 0x485360, light: 0x53606E)
    static let scheduleScope = Color.focus(dark: 0x485360, light: 0x53606E)
    static let scheduleClear = Color.focus(dark: 0x665761, light: 0x6E5F69)
    static let scheduleWeek = Color.focus(dark: 0x435A76, light: 0x4B627E)
    static let blockedBorder = Color.focus(dark: 0x9FABB9, light: 0x768596)

    static func kind(_ kind: String) -> Color {
        switch kind {
        case TaskKinds.exam: return exam
        case TaskKinds.assignment: return assignment
        case TaskKinds.project: return project
        case TaskKinds.life: return life
        default: return study
        }
    }

    // Urgency (UrgencyBlue/Green/Orange/Red, RiskAmber)
    static func tone(_ tone: UrgencyTone) -> Color {
        switch tone {
        case .blue: return Color.focus(dark: 0x8DC8FF, light: 0x245B92)
        case .green: return Color.focus(dark: 0x85DDB2, light: 0x376D47)
        case .yellow: return Color.focus(dark: 0xF2CC61, light: 0x86600E)
        case .orange: return Color.focus(dark: 0xFFBD7E, light: 0xA45B20)
        case .red: return Color.focus(dark: 0xFF8797, light: 0xA33948)
        case .done: return Color.focus(dark: 0x658C85, light: 0x658C85)
        }
    }

    static func priority(_ p: String) -> Color {
        switch TaskPriority.rank(p) {
        case 3: return Color.focus(dark: 0xFF899C, light: 0xB52C37)
        case 2: return Color.focus(dark: 0xE8A19B, light: 0xAD4C45)
        case 0: return tone(.green)
        default: return .secondary
        }
    }
}

/// 시스템 / 화이트 / 다크 (Windows의 화이트·다크 전환)
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "시스템 설정"
        case .light: return "화이트"
        case .dark: return "다크"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Horizontal battery bar. `fromRight` empties from the left (remaining time).
struct Battery: View {
    var level: Double
    var color: Color
    var height: CGFloat = 8
    var fromRight = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: fromRight ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(Theme.track)
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(color)
                    .frame(width: max(0, min(1, level)) * geo.size.width)
            }
        }
        .frame(height: height)
        .accessibilityValue("\(Int(level * 100))%")
    }
}

struct KindBadge: View {
    var kind: String

    var body: some View {
        Text(TaskKinds.display(kind))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.section(kind), in: Capsule())
            .foregroundStyle(Theme.ink(kind))
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line.opacity(0.6), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
    }
}

/// Vertical index tabs, like the Windows sheet index (색인 탭), with Mac selection style.
struct IndexTabs<ID: Hashable>: View {
    struct Item: Identifiable {
        var id: ID
        var title: String
        var icon: String
        var count: Int?
        var tint: Color
    }

    var items: [Item]
    @Binding var selection: ID

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in
                let selected = item.id == selection
                Button {
                    selection = item.id
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(selected ? item.tint : Color.clear)
                            .frame(width: 3, height: 16)
                        Image(systemName: item.icon)
                            .frame(width: 18)
                            .foregroundStyle(selected ? item.tint : .secondary)
                        Text(item.title)
                            .fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 4)
                        if let count = item.count {
                            Text("\(count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.trailing, 8)
                    .contentShape(Rectangle())
                    .background(selected ? Theme.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct EmptyHint: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 12)
    }
}

/// Check row for a plan (task or step).
struct PlanRowView: View {
    @EnvironmentObject var model: AppModel
    var row: PlanRow
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.toggle(row)
            } label: {
                Image(systemName: row.isDone ? "checkmark.circle.fill" : "circle")
                    .font(compact ? .body : .title3)
                    .foregroundStyle(row.isDone ? Theme.kind(row.task.displayKind) : .secondary)
            }
            .buttonStyle(.plain)
            .help(row.isDone ? "완료 취소" : "완료")
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .strikethrough(row.isDone)
                    .foregroundStyle(row.isDone ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(row.title)
                if !compact {
                    HStack(spacing: 6) {
                        Text(row.timeText)
                        let minutes = row.step?.effectiveEstimatedMinutes ?? StudyTime.effectiveEstimate(row.task)
                        if minutes > 0 {
                            Text("· 예상 \(Fmt.duration(minutes))")
                        }
                        if !row.task.subject.isEmpty {
                            Text("· \(row.task.subject)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if compact {
                Text(row.timeText).font(.caption).foregroundStyle(.secondary)
            } else {
                KindBadge(kind: row.task.displayKind)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("편집…") { model.edit(row.task.id) }
            Button("이 일정으로 집중 시작") { model.startFocus(row: row, pomodoro: true) }
        }
    }
}

/// Exam / assignment / project card with D-day and both batteries.
struct DeadlineCard: View {
    @EnvironmentObject var model: AppModel
    var task: TaskItem

    var body: some View {
        let cd = Display.countdown(task, now: model.now, startWaitMinutes: model.prefs.startWaitMinutes)
        let time = Display.timeBattery(task, now: model.now)
        let prog = Display.progressBattery(task.overallProgress)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                KindBadge(kind: task.effectiveKind)
                Text(task.title).font(.headline).lineLimit(1).help(task.title)
                Spacer()
                Text(cd.dayText)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.tone(cd.tone))
            }
            HStack(spacing: 8) {
                if !task.subject.isEmpty {
                    Text(task.subject)
                }
                Text("\(TaskKinds.deadlineLabel(task.effectiveKind)) \(Fmt.monthDayTime.string(from: task.deadline))")
                if let goal = task.goalDeadline {
                    Text("· 목표 \(Fmt.monthDayTime.string(from: goal))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack {
                Text("남은 시간").font(.caption2).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                Battery(level: time.level, color: Theme.tone(time.tone), fromRight: true)
                Text(cd.remainingText).font(.caption2.monospacedDigit()).frame(width: 86, alignment: .trailing)
            }
            HStack {
                Text("공부 진도").font(.caption2).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                Battery(level: prog.level, color: Theme.tone(prog.tone))
                Text("\(task.overallProgress)%" + (task.stepText.isEmpty ? "" : " · \(task.stepText)"))
                    .font(.caption2.monospacedDigit()).frame(width: 86, alignment: .trailing)
            }
        }
        .padding(12)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.kind(task.effectiveKind)).frame(width: 4).padding(.vertical, 10)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.edit(task.id) }
        .contextMenu {
            Button("편집 · 세부계획…") { model.edit(task.id) }
            Button(task.isCompleted ? "완료 취소" : "완료") {
                model.update(task.id) { $0.setCompletion(!$0.isCompleted) }
            }
        }
    }
}

extension Binding where Value == Date? {
    /// Non-optional binding for a DatePicker; writes the fallback when the value was nil.
    func or(_ fallback: Date) -> Binding<Date> {
        Binding<Date>(get: { self.wrappedValue ?? fallback }, set: { self.wrappedValue = $0 })
    }
}

import SwiftUI
import AppKit
import CoreText
import FocusCore

// Shared UI kit that reproduces the Windows FOCUS controls (App.xaml, Ui.cs,
// ManagerDashboard.Controls.cs) at Mac-friendly sizes. Every screen uses these.

// MARK: - Font (FocusRound = Windows "FocusType")

enum FocusFont {
    /// v1.0.9 글꼴 선택 (Windows 1.9.0): id, label, regular/bold PostScript names. All SIL OFL.
    struct Choice {
        let id: String
        let label: String
        let regular: String
        let bold: String
    }

    static let choices: [Choice] = [
        Choice(id: "round", label: "Focus Round (기본)", regular: "FocusRound-Regular", bold: "FocusRound-SemiBold"),
        Choice(id: "pretendard", label: "Pretendard · 깔끔한 고딕", regular: "Pretendard-Regular", bold: "Pretendard-SemiBold"),
        Choice(id: "myeongjo", label: "나눔명조 · 인쇄물", regular: "NanumMyeongjo", bold: "NanumMyeongjoBold"),
        Choice(id: "d2coding", label: "D2Coding · 고정폭", regular: "D2Coding", bold: "D2CodingBold"),
        Choice(id: "orbit", label: "Orbit · 각진 미래형", regular: "Orbit-Regular", bold: "Orbit-Regular"),
        Choice(id: "galmuri", label: "갈무리 · 픽셀", regular: "Galmuri11-Regular", bold: "Galmuri11-Bold"),
    ]

    /// The chosen font id (Preferences "FontChoice"; empty = Focus Round). Set by AppModel.
    static var current = "round"

    static func choice(_ id: String) -> Choice {
        choices.first { $0.id == id } ?? choices[0]
    }

    /// Registers every bundled font. In FOCUS.app they are also loaded by
    /// ATSApplicationFontsPath; for `swift run` we look next to the package.
    static func register() {
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appendingPathComponent("Fonts"))
        }
        var dir = URL(fileURLWithPath: CommandLine.arguments.first ?? "").deletingLastPathComponent()
        for _ in 0..<6 {
            candidates.append(dir.appendingPathComponent("Fonts"))
            dir = dir.deletingLastPathComponent()
        }
        for folder in candidates {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in files where url.pathExtension.lowercased() == "ttf" {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    /// Windows "Bold" is SemiBold. Falls back to Focus Round, then to the system font.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        font(size, bold: bold, id: current)
    }

    static func font(_ size: CGFloat, bold: Bool, id: String) -> Font {
        let picked = choice(id)
        for name in [bold ? picked.bold : picked.regular, bold ? "FocusRound-SemiBold" : "FocusRound-Regular"] {
            if NSFont(name: name, size: size) != nil {
                return Font.custom(name, size: size)
            }
        }
        return Font.system(size: size, weight: bold ? .semibold : .regular, design: .rounded)
    }
}

extension View {
    /// Text in the FOCUS font at a Windows point size.
    func ff(_ size: CGFloat, bold: Bool = false) -> some View {
        font(FocusFont.font(size, bold: bold))
    }
}

// MARK: - Buttons (Windows default: padding 14,8 · font 15 · radius 4)

enum FocusButtonRole {
    case normal, primary, burgundy, availability, scope, clear, week, danger, link
}

struct FocusButtonStyle: ButtonStyle {
    var role: FocusButtonRole = .normal
    var size: CGFloat = 15
    var compact = false

    private var colors: (Color, Color) {
        switch role {
        case .normal: return (Theme.buttonSurface, Theme.ink)
        case .primary: return (Theme.accent, Theme.accentInk)
        case .burgundy: return (Theme.burgundy, Theme.scheduleEndInk)
        case .availability: return (Theme.scheduleAvailability, .white)
        case .scope: return (Theme.scheduleScope, .white)
        case .clear: return (Theme.scheduleClear, .white)
        case .week: return (Theme.scheduleWeek, .white)
        case .danger: return (Theme.buttonSurface, Theme.errorInk)
        case .link: return (.clear, Theme.ink)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let (bg, fg) = colors
        let label = configuration.label
            .font(MacAppearance.controlFont(size, strong: role == .link || role == .primary || role == .burgundy))
            .foregroundStyle(fg)
        return Group {
            if role == .link {
                label
                    .underline()
                    .padding(.vertical, 3)
            } else {
                label
                    .padding(.horizontal, compact ? 9 : 12)
                    .padding(.vertical, compact ? 5 : 7)
                    .frame(minHeight: compact ? 30 : 34)
                    .background(bg, in: RoundedRectangle(cornerRadius: MacAppearance.controlRadius, style: .continuous))
            }
        }
        .contentShape(Rectangle())
        .modifier(MacControlFeedback(pressed: configuration.isPressed))
    }
}

extension View {
    func focusButton(_ role: FocusButtonRole = .normal, size: CGFloat = 15, compact: Bool = false) -> some View {
        buttonStyle(FocusButtonStyle(role: role, size: size, compact: compact))
    }
}

/// Underlined 13pt SemiBold link (Ui.Link).
struct FocusLink: View {
    var title: String
    var action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, action: action).focusButton(.link, size: 13)
    }
}

// MARK: - Panels

/// Card(parent, title): Card background, Line border 1, radius 9, title 18 SemiBold.
struct FocusCard<Content: View>: View {
    var title: String?
    var trailing: AnyView?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, trailing: AnyView? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if title != nil || trailing != nil {
                HStack {
                    if let title {
                        Text(title).ff(18, bold: true).foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MacAppearance.panelRadius, style: .continuous).strokeBorder(MacAppearance.quietBorder, lineWidth: 0.75).allowsHitTesting(false))
    }
}

/// Ui.CategoryRow: kind section background with a 3px left border in kind ink.
struct CategoryRow<Content: View>: View {
    var kind: String
    var done = false
    var padding: CGFloat = 10
    var border: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            content
        }
        .padding(padding)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(done ? Theme.blockFill(kind, done: true) : Theme.section(kind))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5).fill(border ?? Theme.ink(kind)).frame(width: 3).padding(.vertical, 6).allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: MacAppearance.rowRadius, style: .continuous))
    }
}

/// AddLine(label, value): label 13 Muted left, value 14 SemiBold right.
struct AddLine: View {
    var label: String
    var value: String
    var color: Color = Theme.ink

    var body: some View {
        HStack {
            Text(label).ff(13).foregroundStyle(Theme.muted)
            Spacer()
            Text(value).ff(14, bold: true).foregroundStyle(color)
        }
        .padding(.vertical, 3)
    }
}

/// Field caption above a control, like ExtraWindows.Field.
struct FormField<Content: View>: View {
    var label: String
    @ViewBuilder var content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).ff(13).foregroundStyle(Theme.muted)
            content
        }
        .padding(.bottom, 6)
    }
}

/// Windows TextBox look: Field background, Line border, height 39, font 15.
struct FocusTextField: View {
    var placeholder: String
    @Binding var text: String
    var width: CGFloat? = nil
    @FocusState private var focused: Bool

    init(placeholder: String, text: Binding<String>, width: CGFloat? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.width = width
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .ff(15)
            .padding(.horizontal, 10)
            .focused($focused)
            .frame(width: width, height: 39)
            .macField(focused: focused)
    }
}

// MARK: - Easy time input (Windows "시:분" text boxes, made easier)

enum ClockText {
    /// Accepts "9", "930", "0930", "9:30", "21시", "21:5", "24:00" (→ 1440 min if allowed).
    static func parse(_ raw: String, allow24: Bool = false) -> Int? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        s = s.replacingOccurrences(of: "시", with: ":").replacingOccurrences(of: "분", with: "")
        s = s.replacingOccurrences(of: ".", with: ":").replacingOccurrences(of: " ", with: "")
        if s.hasSuffix(":") { s.removeLast() }
        var h = 0
        var m = 0
        if s.contains(":") {
            let p = s.split(separator: ":", omittingEmptySubsequences: false)
            guard p.count == 2, let a = Int(p[0]), let b = Int(p[1].isEmpty ? "0" : String(p[1])) else { return nil }
            h = a
            m = b
        } else {
            guard let n = Int(s) else { return nil }
            if s.count <= 2 {
                h = n
            } else {
                h = n / 100
                m = n % 100
            }
        }
        if allow24 && h == 24 && m == 0 { return 1440 }
        guard (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    static func text(_ minutes: Int?) -> String {
        guard let minutes else { return "" }
        if minutes == 1440 { return "24:00" }
        let v = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", v / 60, v % 60)
    }
}

/// Time input: type "930" or "21:30", use −/+ (15분), or pick from a list.
/// Value is minutes after midnight (nil = empty when `optional`).
struct TimeInput: View {
    @Binding var minutes: Int?
    var optional = false
    var allow24 = false
    var step = 15
    @State private var text = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    init(minutes: Binding<Int?>, optional: Bool = false, allow24: Bool = false, step: Int = 15) {
        self._minutes = minutes
        self.optional = optional
        self.allow24 = allow24
        self.step = step
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField(optional ? "선택" : "09:00", text: $text)
                .textFieldStyle(.plain)
                .ff(16)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .focused($focused)
                .frame(width: 70, height: 39)
                .macField(focused: focused, invalid: invalid)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { commit() }
                }
                .help("예: 9, 930, 21:30")
            Button {
                bump(-step)
            } label: {
                Image(systemName: "minus").frame(width: 14)
            }
            .focusButton(compact: true)
            .help("\(step)분 앞으로")
            Button {
                bump(step)
            } label: {
                Image(systemName: "plus").frame(width: 14)
            }
            .focusButton(compact: true)
            .help("\(step)분 뒤로")
            Menu {
                if optional {
                    Button("비우기") { set(nil) }
                    Divider()
                }
                ForEach(Array(stride(from: 6 * 60, through: 24 * 60 - 30, by: 30)), id: \.self) { m in
                    Button(ClockText.text(m)) { set(m) }
                }
                if allow24 {
                    Button("24:00") { set(1440) }
                }
            } label: {
                Image(systemName: "clock")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("시간 고르기")
        }
        .onAppear { text = ClockText.text(minutes) }
        .onChange(of: minutes) { _, v in
            if !focused { text = ClockText.text(v) }
        }
    }

    private func set(_ v: Int?) {
        minutes = v
        text = ClockText.text(v)
        invalid = false
    }

    private func bump(_ delta: Int) {
        let base = minutes ?? 9 * 60
        let limit = allow24 ? 1440 : 1439
        set(min(limit, max(0, base + delta)))
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty {
            if optional {
                set(nil)
            } else {
                text = ClockText.text(minutes)
            }
            return
        }
        if let v = ClockText.parse(t, allow24: allow24) {
            set(v)
        } else {
            invalid = true
        }
    }
}

/// Seconds-of-day binding adapter for TimeInput (TaskStep stores seconds).
func minutesBinding(seconds: Binding<Int?>) -> Binding<Int?> {
    Binding<Int?>(get: { seconds.wrappedValue.map { $0 / 60 } }, set: { seconds.wrappedValue = $0.map { $0 * 60 } })
}

/// Date input: a big button with the date, a calendar popover and quick picks.
struct DateInput: View {
    @Binding var date: Date?
    var optional = false
    var placeholder = "날짜 선택"
    var range: ClosedRange<Date>? = nil
    @State private var open = false

    init(date: Binding<Date?>, optional: Bool = false, placeholder: String = "날짜 선택", range: ClosedRange<Date>? = nil) {
        self._date = date
        self.optional = optional
        self.placeholder = placeholder
        self.range = range
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                open = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text(date.map { Fmt.monthDay.string(from: $0) } ?? placeholder)
                        .foregroundStyle(date == nil ? Theme.muted : Theme.ink)
                }
                .frame(minWidth: 130, alignment: .leading)
            }
            .focusButton()
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        quick("오늘", 0)
                        quick("내일", 1)
                        quick("모레", 2)
                        quick("다음 주", 7)
                    }
                    DatePicker("", selection: Binding(get: { date ?? Date().startOfDay }, set: { date = $0.startOfDay }), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .frame(width: 260)
                    HStack {
                        if optional {
                            Button("지우기") {
                                date = nil
                                open = false
                            }
                            .focusButton(compact: true)
                        }
                        Spacer()
                        Button("확인") { open = false }
                            .focusButton(.primary, compact: true)
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(14)
            }
            Button {
                shift(-1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 12)
            }
            .focusButton(compact: true)
            .help("하루 전")
            Button {
                shift(1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 12)
            }
            .focusButton(compact: true)
            .help("하루 뒤")
        }
    }

    private func quick(_ title: String, _ days: Int) -> some View {
        Button(title) {
            date = Date().startOfDay.addingDays(days)
            open = false
        }
        .focusButton(compact: true)
    }

    private func shift(_ days: Int) {
        date = (date ?? Date().startOfDay).addingDays(days)
    }
}

/// Non-optional date convenience.
func requiredDate(_ b: Binding<Date>) -> Binding<Date?> {
    Binding<Date?>(get: { b.wrappedValue }, set: { if let v = $0 { b.wrappedValue = v } })
}

// MARK: - Sheet index tabs (SheetIndexButton: top border 4 selected / 2 not)

enum SheetPalette {
    case neutral, green, orange, red, purple, life

    var edge: Color {
        switch self {
        case .neutral: return Theme.accent
        case .green: return Theme.ink(TaskKinds.study)
        case .orange: return Theme.ink(TaskKinds.assignment)
        case .red: return Theme.ink(TaskKinds.exam)
        case .purple: return Theme.ink(TaskKinds.project)
        case .life: return Theme.muted
        }
    }

    var surface: Color {
        switch self {
        case .neutral: return Theme.selected
        case .green: return Theme.blockFill(TaskKinds.study, done: false)
        case .orange: return Theme.blockFill(TaskKinds.assignment, done: false)
        case .red: return Theme.blockFill(TaskKinds.exam, done: false)
        case .purple: return Theme.blockFill(TaskKinds.project, done: false)
        case .life: return Theme.field
        }
    }

    var ink: Color {
        switch self {
        case .neutral: return Theme.ink
        case .green: return Theme.blockInk(TaskKinds.study)
        case .orange: return Theme.blockInk(TaskKinds.assignment)
        case .red: return Theme.blockInk(TaskKinds.exam)
        case .purple: return Theme.blockInk(TaskKinds.project)
        case .life: return Theme.ink
        }
    }

    static func forKind(_ kind: String) -> SheetPalette {
        switch kind {
        case TaskKinds.exam: return .red
        case TaskKinds.assignment: return .orange
        case TaskKinds.project: return .purple
        case TaskKinds.life: return .life
        default: return .green
        }
    }
}

struct SheetTab<Label: View>: View {
    var selected: Bool
    var palette: SheetPalette
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(MacAppearance.controlFont(14, strong: selected))
                .foregroundStyle(selected ? palette.ink : Theme.muted)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(selected ? palette.surface : Theme.buttonSurface.opacity(0.42),
                            in: RoundedRectangle(cornerRadius: MacAppearance.tabRadius, style: .continuous))
                .overlay(alignment: .bottom) {
                    Capsule().fill(palette.edge.opacity(selected ? 1 : 0.6))
                        .frame(width: selected ? 25 : 14, height: selected ? 3 : 2)
                        .padding(.bottom, 3)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? "선택된 시트" : "")
    }
}

// MARK: - Pager (CompactUi.Pager)

struct Pager: View {
    @Binding var page: Int
    var pages: Int
    var count: Int
    var centered = false

    var body: some View {
        if pages > 1 {
            HStack(spacing: 9) {
                if !centered { Spacer() }
                Button("‹ 이전") { page = max(0, page - 1) }
                    .focusButton(size: centered ? 15 : 13, compact: !centered)
                    .disabled(page == 0)
                Text("\(page + 1)/\(pages)  ·  \(count)개").ff(12).foregroundStyle(Theme.muted)
                Button("다음 ›") { page = min(pages - 1, page + 1) }
                    .focusButton(size: centered ? 15 : 13, compact: !centered)
                    .disabled(page >= pages - 1)
                if centered { EmptyView() }
            }
            .frame(maxWidth: .infinity, alignment: centered ? .center : .trailing)
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Batteries (DirectedBattery / DeadlineProgressPair)

struct DeadlineProgressPair: View {
    var task: TaskItem
    var now: Date

    var body: some View {
        let time = Display.timeBattery(task, now: now)
        let prog = Display.progressBattery(task.overallProgress)
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Text("남은 시간").ff(11).foregroundStyle(Theme.muted).frame(width: 50, alignment: .leading)
                Battery(level: time.level, color: Theme.tone(time.tone), height: 7, fromRight: true)
            }
            HStack(spacing: 8) {
                Text("공부 진도").ff(11).foregroundStyle(Theme.muted).frame(width: 50, alignment: .leading)
                Battery(level: prog.level, color: Theme.tone(prog.tone), height: 7)
                    .help("완료한 세부계획 및 기록한 진도")
            }
        }
    }
}

// MARK: - Dialog chrome (CompactUi.Dialog: Canvas background, margin 14, Esc closes)

struct DialogFrame<Content: View>: View {
    var title: String
    var width: CGFloat = 660
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, width: CGFloat = 660, @ViewBuilder content: () -> Content) {
        self.title = title
        self.width = width
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).ff(17, bold: true)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .focusButton(compact: true)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.cardFill.opacity(0.65))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    content
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: width)
        .frame(minHeight: 200, maxHeight: 820)
        .background(Theme.canvas)
        .foregroundStyle(Theme.ink)
    }
}

/// Status line (ErrorInk / SuccessInk), as used under most Windows forms.
struct StatusText: View {
    var text: String?
    var success = false

    var body: some View {
        if let text, !text.isEmpty {
            Text(text).ff(13).foregroundStyle(success ? Theme.successInk : Theme.errorInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

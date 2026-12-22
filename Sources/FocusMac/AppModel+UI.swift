import SwiftUI
import FocusCore

/// Presents `AppModel.prompt` (confirmations, 공부 소요시간) for one window.
/// `active` lets only the frontmost host present (manager, sheet, dialog window or widget).
/// The "FOCUS 알림" toast is a separate always-on-top panel (ToastPanelController, §1.12).
struct ActionPromptHost: ViewModifier {
    @EnvironmentObject var model: AppModel
    var active: Bool

    init(active: Bool = true) {
        self.active = active
    }

    private var confirmBinding: Binding<Bool> {
        Binding(get: {
            guard active else { return false }
            if case .confirm? = model.prompt { return true }
            return false
        }, set: { shown in
            if !shown, case .confirm? = model.prompt { model.answerConfirmation(false) }
        })
    }

    private var durationBinding: Binding<Bool> {
        Binding(get: {
            guard active else { return false }
            if case .durations? = model.prompt { return true }
            return false
        }, set: { shown in
            if !shown, case .durations? = model.prompt { model.answerDurations(nil) }
        })
    }

    private var request: ConfirmationRequest? {
        if case .confirm(let r)? = model.prompt { return r }
        return nil
    }

    private var questions: [DurationQuestion] {
        if case .durations(let q)? = model.prompt { return q }
        return []
    }

    private func message(_ r: ConfirmationRequest) -> String {
        if r.kind == .conflicts {
            let lines = r.conflicts.prefix(8).map { c in
                "\(c.left.title) ↔ \(c.right.title)\n\(Fmt.monthDayTime.string(from: c.start)) – \(Fmt.monthDayTime.string(from: c.end))"
            }
            return r.message + "\n아래 시간대를 확인하세요. 그대로 저장해도 기존 일정은 덮어쓰지 않습니다.\n\n" + lines.joined(separator: "\n")
        }
        return r.message
    }

    func body(content: Content) -> some View {
        content
            .alert(request?.title ?? "", isPresented: confirmBinding, presenting: request) { r in
                Button(r.kind == .conflicts ? "겹쳐도 저장" : "예") { model.answerConfirmation(true) }
                Button(r.kind == .conflicts ? "돌아가서 수정" : "아니요", role: .cancel) { model.answerConfirmation(false) }
            } message: { r in
                Text(message(r))
            }
            .sheet(isPresented: durationBinding) {
                DurationPromptView(questions: questions)
                    .environmentObject(model)
                    .preferredColorScheme(model.theme == "dark" ? .dark : .light)
            }
            .onAppear {
                ToastPanelController.shared.install(model: model)
            }
    }
}

/// 공부 소요시간 (§3.8, 420 wide) for each question of the running action.
struct DurationPromptView: View {
    @EnvironmentObject var model: AppModel
    var questions: [DurationQuestion]
    @State private var texts: [String: String] = [:]

    private func text(_ q: DurationQuestion) -> String {
        texts[q.id] ?? String(q.estimate)
    }

    private func feedback(_ q: DurationQuestion) -> String {
        guard let n = Int(text(q).trimmingCharacters(in: .whitespaces)), n >= 0, n <= 100000 else { return "0~100000분으로 입력하세요." }
        let category = DurationFeedback.category(minutes: n, estimate: q.estimate)
        let line = DurationFeedback.lines(category).first ?? ""
        return line + DurationFeedback.suffix(minutes: n, estimate: q.estimate)
    }

    private func binding(_ q: DurationQuestion) -> Binding<String> {
        Binding(get: { text(q) }, set: { texts[q.id] = $0 })
    }

    private func save() {
        var answers: [String: Int] = [:]
        for q in questions {
            if let n = Int(text(q).trimmingCharacters(in: .whitespaces)), n >= 0, n <= 100000 {
                answers[q.id] = n
            }
        }
        model.answerDurations(answers)
    }

    var body: some View {
        DialogFrame("공부 소요시간", width: 420) {
            ForEach(questions) { q in
                questionView(q)
            }
            ShellWideButton("시간 저장", role: .primary) { save() }
                .keyboardShortcut(.defaultAction)
            ShellWideButton("예상시간 사용") { model.answerDurations([:]) }
            ShellWideButton("취소") { model.answerDurations(nil) }
        }
    }

    private func questionView(_ q: DurationQuestion) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(q.title).ff(17, bold: true).foregroundStyle(Theme.ink)
            Text("이번에 새로 끝낸 분량의 소요시간을 입력하세요.").ff(13).foregroundStyle(Theme.muted)
            FormField("실제 소요시간 (분)") {
                FocusTextField(placeholder: "\(q.estimate)", text: binding(q))
            }
            Text(feedback(q)).ff(13).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 6)
    }
}

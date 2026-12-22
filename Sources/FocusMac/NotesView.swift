import SwiftUI
import FocusCore

struct NotesView: View {
    @EnvironmentObject var model: AppModel
    @State private var order = NotesBook.Order.deadline
    @State private var completed = false
    @State private var query = ""
    @State private var editing: TaskItem?
    @State private var draft = ""
    @State private var error = ""

    var body: some View {
        let rows = NotesBook.filtered(model.tasks, order: order, completed: completed, query: query)
        VStack(alignment: .leading, spacing: 12) {
            Text("메모가 있는 일정 \(rows.count)개").ff(13).foregroundStyle(Theme.muted)
            HStack {
                TextField("제목·메모 검색", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Picker("", selection: $order) {
                    Text("마감 순").tag(NotesBook.Order.deadline)
                    Text("종류별").tag(NotesBook.Order.kind)
                    Text("최근 수정").tag(NotesBook.Order.recent)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 250)
                Picker("", selection: $completed) {
                    Text("진행 중").tag(false)
                    Text("완료 포함").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 150)
            }
            if rows.isEmpty {
                Text("표시할 메모가 없어요. 일정 상세 편집에서 메모를 추가하세요.").ff(14).foregroundStyle(Theme.muted)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(rows) { task in card(task) }
                }.padding(.bottom, 12)
            }
        }
        .sheet(item: $editing) { task in
            VStack(alignment: .leading, spacing: 12) {
                Text(task.title + " · 메모").ff(18, bold: true)
                TextEditor(text: $draft).font(.system(size: 14)).frame(minHeight: 180)
                    .padding(5).overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.muted.opacity(0.4)))
                Text(error).foregroundStyle(Theme.errorInk)
                HStack {
                    Spacer()
                    Button("취소") { editing = nil }.focusButton()
                    Button("저장") {
                        guard model.tasks.contains(where: { $0.id == task.id && !$0.archived }) else { error = "일정이 변경되었습니다."; return }
                        let r = model.commitTasks(label: "메모 수정") { list in
                            if let i = list.firstIndex(where: { $0.id == task.id }) { list[i].updateNotes(draft) }
                        }
                        if r.ok { editing = nil } else { error = r.message ?? "저장 실패" }
                    }.focusButton(.primary).keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 530).background(Theme.canvas)
        }
    }
    private func card(_ task: TaskItem) -> some View {
        FocusCard {
            HStack(alignment: .top) {
                Text(task.title).ff(15, bold: true).foregroundStyle(Theme.ink(task.displayKind))
                    .strikethrough(task.isCompleted)
                Spacer(minLength: 4)
                Text(task.effectiveKind == TaskKinds.study ? "마감 없음" :
                     (task.effectiveKind == TaskKinds.exam ? "📝 " : "📌 ") + Fmt.monthDayTime.string(from: NotesBook.due(task)))
                    .ff(11, bold: true).foregroundStyle(Theme.ink(task.displayKind))
            }
            Text(TaskKinds.display(task.displayKind)).ff(11).foregroundStyle(Theme.ink(task.displayKind))
            ForEach(Array(NotesBook.lines(task.notes).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").foregroundStyle(Theme.muted)
                    Text(line).ff(13).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                Text(task.archived ? "보관된 일정" : "메모 수정").ff(11).foregroundStyle(Theme.muted)
                Spacer()
                if let at = task.notesUpdatedAt { Text(Fmt.md.string(from: at) + " 수정").ff(11).foregroundStyle(Theme.muted) }
            }
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.kind(task.displayKind)).frame(width: 4)
        }
        .opacity(task.isCompleted || task.archived ? 0.7 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if !task.archived { draft = task.notes; error = ""; editing = task } }
    }
}

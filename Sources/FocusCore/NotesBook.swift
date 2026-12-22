import Foundation

public extension TaskItem {
    var notes: String {
        get { raw.str("Notes") ?? "" }
        set { raw.setStr("Notes", newValue.isEmpty ? nil : newValue) }
    }
    var notesUpdatedAt: Date? {
        get { raw.date("NotesUpdatedAt") }
        set { raw.setOptionalDate("NotesUpdatedAt", newValue) }
    }
    mutating func updateNotes(_ text: String, now: Date = Date()) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value != notes {
            notes = value
            notesUpdatedAt = value.isEmpty ? nil : now
        }
    }
}

public enum NotesBook {
    public enum Order: String, CaseIterable { case deadline, kind, recent }
    public static func lines(_ value: String) -> [String] {
        value.components(separatedBy: .newlines).compactMap {
            var line = $0.trimmingCharacters(in: .whitespaces)
            if let first = line.first, "•·‧∙".contains(first) ||
                ("-*".contains(first) && line.dropFirst().first?.isWhitespace == true) {
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            return line.isEmpty ? nil : line
        }
    }
    public static func due(_ task: TaskItem) -> Date {
        task.effectiveKind == TaskKinds.study ? .distantFuture : WorkloadPlan.cutoff(task)
    }
    public static func filtered(_ tasks: [TaskItem], order: Order, completed: Bool, query: String) -> [TaskItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let ranks = [TaskKinds.exam, TaskKinds.assignment, TaskKinds.project, TaskKinds.study]
        return tasks.filter {
            !$0.notes.isEmpty && (completed || (!$0.archived && !$0.isCompleted)) &&
            (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.notes.localizedCaseInsensitiveContains(q))
        }.sorted {
            if order == .recent && $0.notesUpdatedAt != $1.notesUpdatedAt {
                return ($0.notesUpdatedAt ?? .distantPast) > ($1.notesUpdatedAt ?? .distantPast)
            }
            if order == .kind {
                let a = ranks.firstIndex(of: $0.effectiveKind) ?? ranks.count
                let b = ranks.firstIndex(of: $1.effectiveKind) ?? ranks.count
                if a != b { return a < b }
            }
            if order == .deadline && $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
            if due($0) != due($1) { return due($0) < due($1) }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
}

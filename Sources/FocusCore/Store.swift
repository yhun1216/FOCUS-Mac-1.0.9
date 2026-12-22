import Foundation

public enum StoreError: Error, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let m): return m
        }
    }
}

/// tasks.json + preferences.json with the FOCUS protection rules:
/// atomic writes, snapshot backups, and no saving after a failed load.
public final class DataStore {
    public let directory: URL
    static var snapshotSequence = 0
    public private(set) var tasksLoaded = true
    public private(set) var prefsLoaded = true
    private let fm = FileManager.default

    public var tasksFile: URL { directory.appendingPathComponent("tasks.json") }
    public var prefsFile: URL { directory.appendingPathComponent("preferences.json") }
    public var backupDirectory: URL { directory.appendingPathComponent("backups") }
    public var dailyDirectory: URL { directory.appendingPathComponent("backups-daily") }
    public var fullBackupDirectory: URL { directory.appendingPathComponent("full-backups") }
    public var focusRecoveryFile: URL { directory.appendingPathComponent("focus-recovery.json") }
    public var themeFile: URL { directory.appendingPathComponent("theme.txt") }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("FOCUS", isDirectory: true)
    }

    public init(directory: URL = DataStore.defaultDirectory) {
        self.directory = directory
    }

    // MARK: Reading

    /// TaskStore.Read: parses and normalises like Windows (Kind, HasDeadline,
    /// step ids, ledger validity, postponement import, study re-anchoring, estimates).
    public static func readTasks(_ data: Data) throws -> [TaskItem] {
        guard case .array(let items) = try JSONParser.parse(data) else {
            throw StoreError.invalid("할 일 목록 형식이 올바르지 않습니다.")
        }
        var out: [TaskItem] = []
        for v in items {
            guard var obj = v.objectValue else { throw StoreError.invalid("잘못된 일정이 있습니다.") }
            guard obj.date("Deadline") != nil else { throw StoreError.invalid("잘못된 일정이 있습니다.") }
            if (obj.str("Id") ?? "").isEmpty { obj.setStr("Id", newId()) }
            var steps = obj.objects("Steps")
            for i in steps.indices where (steps[i].str("Id") ?? "").isEmpty {
                steps[i].setStr("Id", newId())
            }
            obj.setObjects("Steps", steps)
            if obj["Subject"] == nil || obj["Subject"]?.isNull == true { obj.setStr("Subject", "") }
            obj.setObjects("DailyGoals", obj.objects("DailyGoals"))
            obj.setObjects("Postponements", obj.objects("Postponements"))
            obj.setObjects("RecoveryMoves", obj.objects("RecoveryMoves"))
            var task = TaskItem(raw: obj)
            task.kindRaw = task.effectiveKind
            task.hasDeadline = TaskKinds.deadlineOnly(task.effectiveKind)
            if task.dailyGoals.contains(where: { !StudyDuration.valid($0) }) {
                throw StoreError.invalid("공부시간 기록의 진척 구간이 올바르지 않습니다.")
            }
            PostponementLog.initialize(&task)
            if task.effectiveKind == TaskKinds.study, let studyDay = task.plannedDate, let start = task.startTime, start.startOfDay != studyDay.startOfDay {
                let previousDeadline = task.deadline
                StudyTime.moveStudy(&task, studyDay)
                if task.deadline != previousDeadline { task.alertStage = 0 }
            }
            StudyTime.repairMissingEstimates(&task)
            out.append(task)
        }
        return out
    }

    public static func encodeTasks(_ tasks: [TaskItem]) -> Data {
        JSONWriter.data(.array(tasks.map { .object($0.raw) }))
    }

    /// Preferences.Load: parse, repair and clamp; throws for data Windows refuses.
    public static func readPreferences(_ data: Data) throws -> Preferences {
        guard case .object(let obj) = try JSONParser.parse(data) else {
            throw StoreError.invalid("설정 형식이 올바르지 않습니다.")
        }
        return try Preferences.normalize(obj)
    }

    /// Returns (tasks, message). A message means something needs the user's attention.
    public func loadTasks() -> ([TaskItem], String?) {
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            guard fm.fileExists(atPath: tasksFile.path) else { return ([], nil) }
            let tasks = try DataStore.readTasks(Data(contentsOf: tasksFile))
            tasksLoaded = true
            do {
                try snapshot()
            } catch {
                return (tasks, "자동 백업을 만들지 못했습니다: \(error.localizedDescription)")
            }
            return (tasks, nil)
        } catch {
            tasksLoaded = false
            return ([], "기존 목록을 읽을 수 없습니다. 원본 보호를 위해 저장을 중지합니다. 설정 → 백업에서 복원하세요.\n\(error.localizedDescription)")
        }
    }

    public func loadPreferences() -> (Preferences, String?) {
        do {
            guard fm.fileExists(atPath: prefsFile.path) else { return (Preferences(), nil) }
            let p = try DataStore.readPreferences(Data(contentsOf: prefsFile))
            prefsLoaded = true
            return (p, nil)
        } catch {
            prefsLoaded = false
            return (Preferences(), "설정 읽기 실패 · 원본 preferences.json 보호를 위해 설정 저장을 중지합니다. \(error.localizedDescription)")
        }
    }

    // MARK: Writing

    /// TaskStore.Save(out committed): `committed` is true when tasks.json holds
    /// `tasks` (a message may still report a backup problem).
    public func saveTasksResult(_ tasks: [TaskItem]) -> (committed: Bool, message: String?) {
        guard tasksLoaded else { return (false, "기존 데이터 보호 중입니다. 저장하지 않았습니다.") }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            // Preserve the last known good file even for a no-op save.
            try snapshot()
            let bytes = DataStore.encodeTasks(tasks)
            if let current = try? Data(contentsOf: tasksFile), current == bytes {
                return (true, nil)
            }
            try bytes.write(to: tasksFile, options: .atomic)
            do {
                try snapshot()
            } catch {
                return (true, "할 일은 저장했지만 자동 백업에 실패했습니다: \(error.localizedDescription)")
            }
            return (true, nil)
        } catch {
            return (false, "저장 실패: \(error.localizedDescription)")
        }
    }

    @discardableResult
    public func saveTasks(_ tasks: [TaskItem]) -> String? {
        saveTasksResult(tasks).message
    }

    @discardableResult
    public func savePreferences(_ prefs: Preferences) -> String? {
        guard prefsLoaded else { return "설정 읽기에 실패해 설정 저장을 중지했습니다." }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONWriter.data(.object(prefs.raw)).write(to: prefsFile, options: .atomic)
            return nil
        } catch {
            return "설정 저장 실패: \(error.localizedDescription)"
        }
    }

    // MARK: Backups

    public func backups() -> [URL] {
        let files = (try? fm.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public func dailyBackups() -> [URL] {
        let files = (try? fm.contentsOfDirectory(at: dailyDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Copy of the current tasks.json before it changes. Keeps the latest 30 snapshots
    /// plus one per day for 14 days, so many quick edits cannot push out yesterday's state.
    func snapshot() throws {
        guard fm.fileExists(atPath: tasksFile.path) else { return }
        try fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let current = try Data(contentsOf: tasksFile)
        if let last = backups().first, let previous = try? Data(contentsOf: last), previous == current {
            // unchanged since the last snapshot
        } else {
            // Stamp plus a per-process sequence keeps names unique and time-ordered.
            DataStore.snapshotSequence += 1
            let name = Fmt.stamp.string(from: Date()) + String(format: "-%06d", DataStore.snapshotSequence % 1_000_000) + ".json"
            try current.write(to: backupDirectory.appendingPathComponent(name), options: .atomic)
            for old in backups().dropFirst(30) {
                try? fm.removeItem(at: old)
            }
        }
        try fm.createDirectory(at: dailyDirectory, withIntermediateDirectories: true)
        let daily = dailyDirectory.appendingPathComponent(Fmt.dayKey.string(from: Date()) + ".json")
        if !fm.fileExists(atPath: daily.path) {
            try current.write(to: daily, options: .atomic)
        }
        for old in dailyBackups().dropFirst(14) {
            try? fm.removeItem(at: old)
        }
    }

    public func backupNow() -> String? {
        guard tasksLoaded else { return "현재 데이터가 손상되어 백업할 수 없습니다." }
        do {
            try snapshot()
            return nil
        } catch {
            return "백업 실패: \(error.localizedDescription)"
        }
    }

    /// Restores a snapshot after validating it. The damaged or current file is kept aside.
    public func restore(_ url: URL) -> ([TaskItem]?, String?) {
        let known = (backups() + dailyBackups()).map { $0.standardizedFileURL.path }
        if !known.contains(url.standardizedFileURL.path) {
            return (nil, "선택한 백업이 없습니다.")
        }
        do {
            let data = try Data(contentsOf: url)
            let restored = try DataStore.readTasks(data)
            if fm.fileExists(atPath: tasksFile.path) {
                let aside = directory.appendingPathComponent("tasks.json.before-restore-" + Fmt.stamp.string(from: Date()))
                try fm.copyItem(at: tasksFile, to: aside)
            }
            try data.write(to: tasksFile, options: .atomic)
            tasksLoaded = true
            return (restored, nil)
        } catch {
            return (nil, "복원 실패: \(error.localizedDescription)")
        }
    }

    /// Full backup (tasks, preferences, theme, focus recovery) — see FullBackup.
    public func fullBackup(kind: String = "manual") -> String? {
        do {
            try FullBackup(directory: directory).create(Date(), kind)
            return nil
        } catch {
            return "전체 백업 실패: \(error.localizedDescription)"
        }
    }

    /// Deletes every schedule, record and setting after a full backup (새로 시작).
    public func resetAll() -> String? {
        if let err = fullBackup() { return err }
        do {
            for file in [tasksFile, prefsFile] where fm.fileExists(atPath: file.path) {
                try fm.removeItem(at: file)
            }
            for folder in [backupDirectory, dailyDirectory] where fm.fileExists(atPath: folder.path) {
                try fm.removeItem(at: folder)
            }
            tasksLoaded = true
            prefsLoaded = true
            return nil
        } catch {
            return "초기화 실패: \(error.localizedDescription)"
        }
    }
}

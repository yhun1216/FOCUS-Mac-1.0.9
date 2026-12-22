import Foundation

/// A checkpoint of exactly one running study segment (never a break).
/// Stable IDs make a crash between preference save and checkpoint deletion safe.
public struct PendingFocusSegment: Equatable {
    public var id: String
    public var start: Date
    public var targetEnd: Date
    public var observedUntil: Date
    public var subject: String
    public var title: String
    public var taskId: String?
    public var stepId: String?

    public init(id: String, start: Date, targetEnd: Date, observedUntil: Date, subject: String, title: String, taskId: String?, stepId: String?) {
        self.id = id
        self.start = start
        self.targetEnd = targetEnd
        self.observedUntil = observedUntil
        self.subject = subject
        self.title = title
        self.taskId = taskId
        self.stepId = stepId
    }

    public var isValid: Bool {
        !id.trimmingCharacters(in: .whitespaces).isEmpty && start > Date(timeIntervalSince1970: -62135596800 + 1)
            && targetEnd > start && targetEnd.timeIntervalSince(start) <= 86400
            && observedUntil >= start && observedUntil <= targetEnd
    }

    /// Advances the verified endpoint (never backwards, capped at the target).
    public func observe(_ at: Date) -> PendingFocusSegment {
        let bounded = at < start ? start : (at > targetEnd ? targetEnd : at)
        var copy = self
        copy.observedUntil = bounded > observedUntil ? bounded : observedUntil
        return copy
    }

    public var hasStudy: Bool { observedUntil > start }

    /// Wall-clock vs monotonic gap check: sleep, suspend or clock edits.
    public static func uncertainGap(_ previous: Date, _ now: Date, _ elapsed: TimeInterval) -> Bool {
        let wall = now.timeIntervalSince(previous)
        return wall < 0 || elapsed < 0 || wall > 15 || elapsed > 15 || abs(wall - elapsed) > 2
    }

    var json: JSONObject {
        var o = JSONObject()
        o.setStr("Id", id)
        o.setRequiredDate("Start", start)
        o.setRequiredDate("TargetEnd", targetEnd)
        o.setRequiredDate("ObservedUntil", observedUntil)
        o.setStr("Subject", subject)
        o.setStr("Title", title)
        o.setStr("TaskId", taskId)
        o.setStr("StepId", stepId)
        return o
    }

    init?(json o: JSONObject) {
        guard let id = o.str("Id"), let start = o.date("Start"), let targetEnd = o.date("TargetEnd"), let observed = o.date("ObservedUntil"),
              let subject = o.str("Subject"), let title = o.str("Title") else { return nil }
        self.id = id
        self.start = start
        self.targetEnd = targetEnd
        self.observedUntil = observed
        self.subject = subject
        self.title = title
        self.taskId = o.str("TaskId")
        self.stepId = o.str("StepId")
    }
}

public enum FocusRecoveryError: Error, LocalizedError {
    case invalidFile
    case invalidRecord
    case pendingOther
    case otherId

    public var errorDescription: String? {
        switch self {
        case .invalidFile: return "집중 복구 파일의 형식이 올바르지 않습니다."
        case .invalidRecord: return "잘못된 집중 기록입니다."
        case .pendingOther: return "이전 집중 기록을 먼저 복구해야 합니다."
        case .otherId: return "다른 집중 기록은 삭제할 수 없습니다."
        }
    }
}

/// focus-recovery.json writer (atomic temp + rename, fsync).
public final class FocusRecoveryJournal {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func read() throws -> PendingFocusSegment? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        guard let obj = try JSONParser.parse(data).objectValue, let checkpoint = PendingFocusSegment(json: obj), checkpoint.isValid else {
            throw FocusRecoveryError.invalidFile
        }
        return checkpoint
    }

    public func write(_ checkpoint: PendingFocusSegment) throws {
        if !checkpoint.isValid { throw FocusRecoveryError.invalidRecord }
        if let previous = try read() {
            if previous.id != checkpoint.id || previous.start != checkpoint.start || previous.targetEnd != checkpoint.targetEnd || previous.observedUntil > checkpoint.observedUntil {
                throw FocusRecoveryError.pendingOther
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = URL(fileURLWithPath: url.path + ".tmp")
        let bytes = JSONWriter.data(.object(checkpoint.json))
        // createFile replaces a stale temp file but fails on a directory, keeping the previous checkpoint.
        guard fm.createFile(atPath: temp.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: temp)
        do {
            try handle.write(contentsOf: bytes)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        if rename(temp.path, url.path) != 0 {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Explicit user action only: keep even an unreadable file byte-for-byte.
    public func archive(now: Date = Date()) throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        let target = URL(fileURLWithPath: url.path + ".preserved-" + Fmt.compactStamp.string(from: now) + "-" + newId() + ".json")
        try fm.moveItem(at: url, to: target)
        return target
    }

    public func clear(_ id: String) throws {
        guard let previous = try read() else { return }
        if previous.id != id { throw FocusRecoveryError.otherId }
        try FileManager.default.removeItem(at: url)
    }
}

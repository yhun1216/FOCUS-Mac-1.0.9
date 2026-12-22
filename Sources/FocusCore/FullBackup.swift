import Foundation
import CryptoKit

/// Self-contained set of the four persistent files (Windows FullBackup.cs).
/// Windows writes a zip; this build writes a folder with the same file set and a
/// manifest.json of SHA-256 hashes. Restore is staged and replayed at startup
/// before anything loads.
public final class FullBackup {
    public static let names = ["tasks.json", "preferences.json", "theme.txt", "focus-recovery.json"]
    static let manifest = "manifest.json"

    public let root: URL
    private let fm = FileManager.default

    public var folder: URL { root.appendingPathComponent("full-backups", isDirectory: true) }
    public var pending: URL { root.appendingPathComponent("restore-pending", isDirectory: true) }

    public init(directory: URL) {
        root = directory
    }

    /// Backup folders, newest first (names start with a sortable stamp).
    public func backups() -> [URL] {
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.filter { url in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue && !url.lastPathComponent.hasSuffix(".tmp")
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func stamp(_ now: Date) -> String {
        let ticks = Int((now.timeIntervalSince1970 - now.timeIntervalSince1970.rounded(.down)) * 10_000_000)
        return Fmt.compactStamp.string(from: now) + "-" + String(format: "%07d", ticks)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02X", $0) }.joined()
    }

    /// Creates "{stamp}-{kind}" (manual, daily, before-restore). Returns the folder.
    @discardableResult
    public func create(_ now: Date, _ kind: String) throws -> URL {
        if fm.fileExists(atPath: pending.path) { throw StoreError.invalid("복원 대기 중입니다.") }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(FullBackup.stamp(now) + "-" + kind, isDirectory: true)
        let temp = URL(fileURLWithPath: path.path + ".tmp", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        if fm.fileExists(atPath: temp.path) { try fm.removeItem(at: temp) }
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        var hashes = JSONObject()
        for name in FullBackup.names {
            let source = root.appendingPathComponent(name)
            guard fm.fileExists(atPath: source.path) else { continue }
            let bytes = try Data(contentsOf: source)
            try bytes.write(to: temp.appendingPathComponent(name), options: .atomic)
            hashes.setStr(name, FullBackup.sha256(bytes))
        }
        try JSONWriter.data(.object(hashes)).write(to: temp.appendingPathComponent(FullBackup.manifest), options: .atomic)
        _ = try read(temp)
        try fm.moveItem(at: temp, to: path)
        return path
    }

    /// Once per calendar day; keeps the latest 7 daily backups (manual ones are kept).
    public func daily(_ now: Date) throws {
        let date = Fmt.compactDay.string(from: now)
        let exists = backups().contains { $0.lastPathComponent.hasPrefix(date) && $0.lastPathComponent.hasSuffix("-daily") }
        if !exists {
            try create(now, "daily")
        }
        let dailies = backups().filter { $0.lastPathComponent.hasSuffix("-daily") }
        for old in dailies.dropFirst(7) {
            try fm.removeItem(at: old)
        }
    }

    /// Validates a backup folder and returns its files.
    func read(_ path: URL) throws -> [String: Data] {
        let manifestURL = path.appendingPathComponent(FullBackup.manifest)
        guard fm.fileExists(atPath: manifestURL.path) else { throw StoreError.invalid("백업 목록이 없습니다.") }
        guard let hashes = try JSONParser.parse(Data(contentsOf: manifestURL)).objectValue else {
            throw StoreError.invalid("백업 목록 오류")
        }
        let present = ((try? fm.contentsOfDirectory(atPath: path.path)) ?? []).filter { !$0.hasPrefix(".") }
        if hashes.keys.contains(where: { !FullBackup.names.contains($0) }) || present.count != hashes.keys.count + 1 {
            throw StoreError.invalid("백업 파일 구성 오류")
        }
        var files: [String: Data] = [:]
        for pair in hashes.pairs {
            let file = path.appendingPathComponent(pair.key)
            guard fm.fileExists(atPath: file.path) else { throw StoreError.invalid("백업 파일 누락") }
            let bytes = try Data(contentsOf: file)
            if FullBackup.sha256(bytes) != pair.value.stringValue {
                throw StoreError.invalid("백업 무결성 오류")
            }
            files[pair.key] = bytes
        }
        return files
    }

    /// Validates, takes a "before-restore" backup, then stages the restore for the next launch.
    public func stage(_ path: URL, _ now: Date) throws {
        if !backups().contains(where: { $0.standardizedFileURL.path == path.standardizedFileURL.path }) {
            throw StoreError.invalid("선택한 전체 백업이 없습니다.")
        }
        _ = try read(path)
        try create(now, "before-restore")
        let temp = URL(fileURLWithPath: pending.path + ".tmp", isDirectory: true)
        if fm.fileExists(atPath: temp.path) { try fm.removeItem(at: temp) }
        try fm.copyItem(at: path, to: temp)
        if fm.fileExists(atPath: pending.path) { try fm.removeItem(at: pending) }
        try fm.moveItem(at: temp, to: pending)
    }

    /// Replays a staged restore. Safe to call again if interrupted.
    public func applyPending() throws {
        guard fm.fileExists(atPath: pending.path) else { return }
        let files = try read(pending)
        for name in FullBackup.names {
            let target = root.appendingPathComponent(name)
            if let bytes = files[name] {
                try bytes.write(to: target, options: .atomic)
            } else if fm.fileExists(atPath: target.path) {
                try fm.removeItem(at: target)
            }
        }
        try fm.removeItem(at: pending)
    }
}

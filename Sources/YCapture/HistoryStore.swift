import Foundation

struct HistoryRetention: Equatable, Sendable {
    enum Unit: String, Sendable {
        case hours, days
        var label: String { self == .hours ? "小时" : "天" }
    }

    var enabled = true
    var amount = 7
    var unit = Unit.days

    func expiration(of entry: HistoryEntry) -> Date? {
        guard enabled, amount > 0 else { return nil }
        return entry.date.addingTimeInterval(TimeInterval(amount) * (unit == .hours ? 3600 : 86400))
    }

    func expired(_ entry: HistoryEntry, at now: Date) -> Bool {
        guard let expiration = expiration(of: entry) else { return false }
        return expiration <= now
    }
}

struct HistoryEntry: Identifiable, Equatable {
    let id: URL
    let date: Date
}

// All file operations run on one serial queue, including pruning after a limit change.
final class HistoryStore: Sendable {
    private let directory: URL
    private var files: FileManager { .default }

    init(directory: URL) {
        self.directory = directory
    }

    func insert(_ png: Data, at date: Date = Date()) throws {
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let name = "\(date.timeIntervalSince1970)-\(UUID().uuidString).png"
        try png.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    func entries(limit: Int, retention: HistoryRetention = HistoryRetention(), now: Date = Date()) throws -> [HistoryEntry] {
        guard files.fileExists(atPath: directory.path) else { return [] }
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let entries = urls.compactMap { url -> HistoryEntry? in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1)
            guard url.pathExtension == "png", parts.count == 2, UUID(uuidString: String(parts[1])) != nil,
                  let timestamp = Double(parts[0]), timestamp.isFinite else { return nil }
            return HistoryEntry(id: url, date: Date(timeIntervalSince1970: timestamp))
        }.sorted { $0.date > $1.date }
        let kept = entries.prefix(limit).prefix { !retention.expired($0, at: now) }
        for entry in entries.dropFirst(kept.count) { try remove(entry) }
        return Array(kept)
    }

    func remove(_ entry: HistoryEntry) throws {
        do { try files.removeItem(at: entry.id) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { }
    }
}

import Foundation

@main
struct HistoryStoreTests {
    static func main() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: directory) }
        let store = HistoryStore(directory: directory)
        let initial = try store.entries(limit: 30)
        precondition(initial.isEmpty)
        for value in 1...4 { try store.insert(Data([UInt8(value)])) }
        let other = directory.appending(path: "unrelated.png")
        try Data().write(to: other)
        let reopened = HistoryStore(directory: directory)
        let newest = try reopened.entries(limit: 3)
        let values = try newest.map { try Data(contentsOf: $0.id) }
        precondition(values == [Data([4]), Data([3]), Data([2])])
        try reopened.remove(newest[1])
        let afterRemoval = try store.entries(limit: 30)
        precondition(afterRemoval == [newest[0], newest[2]])
        let reduced = try store.entries(limit: 1)
        precondition(reduced == [newest[0]])
        _ = try store.entries(limit: 0)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for age in [86401, 86400, 86399, 3600, 3599, 0] {
            try store.insert(Data([7]), at: now.addingTimeInterval(-Double(age)))
        }
        let disabled = try store.entries(limit: 30, retention: HistoryRetention(enabled: false), now: now)
        precondition(disabled.count == 6)
        let day = HistoryRetention(enabled: true, amount: 1, unit: .days)
        let daily = try reopened.entries(limit: 30, retention: day, now: now)
        precondition(daily == Array(disabled.prefix(4)))
        let hour = HistoryRetention(enabled: true, amount: 1, unit: .hours)
        let hourly = try store.entries(limit: 3, retention: hour, now: now)
        precondition(hourly == Array(disabled.prefix(2)))
        let capped = try reopened.entries(limit: 1, retention: hour, now: now)
        precondition(capped == [disabled[0]])
        let expired = try store.entries(limit: 30, retention: hour, now: now.addingTimeInterval(3600))
        precondition(expired.isEmpty)
        try store.insert(Data([1]), at: now.addingTimeInterval(-7 * 86400))
        try store.insert(Data([2]), at: now.addingTimeInterval(-7 * 86400 + 1))
        let preserved = try store.entries(limit: 30, retention: HistoryRetention(enabled: false), now: now)
        precondition(preserved.count == 2)
        let defaults = try reopened.entries(limit: 30, now: now)
        precondition(defaults == [preserved[0]])
        _ = try store.entries(limit: 0)
        let remaining = try fm.contentsOfDirectory(atPath: directory.path)
        precondition(remaining == ["unrelated.png"])
        print("HistoryStore tests passed")
    }
}

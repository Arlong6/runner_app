import Foundation

/// 使用者設了提醒的賽事（以 cid 為鍵），只存本機 UserDefaults。
@MainActor
final class ReminderStore: ObservableObject {
    /// 每場預留 3 格待發通知，20 場 = 60 格，保留 4 格給「報名日期已公布」。
    static let limit = 20

    @Published private(set) var raceIDs: [String]

    /// 重排時曾是「報名日未公布」的場次；之後出現日期時用來判斷要不要發「已公布」。
    var wasUnannounced: Set<String> {
        didSet { defaults.set(Array(wasUnannounced).sorted(), forKey: Keys.wasUnannounced) }
    }

    /// 已發過「報名日期已公布」的場次，每場只發一次。
    var announcedSent: Set<String> {
        didSet { defaults.set(Array(announcedSent).sorted(), forKey: Keys.announcedSent) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let raceIDs = "reminders.raceIDs"
        static let wasUnannounced = "reminders.wasUnannounced"
        static let announcedSent = "reminders.announcedSent"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        raceIDs = defaults.stringArray(forKey: Keys.raceIDs) ?? []
        wasUnannounced = Set(defaults.stringArray(forKey: Keys.wasUnannounced) ?? [])
        announcedSent = Set(defaults.stringArray(forKey: Keys.announcedSent) ?? [])
    }

    func contains(_ id: String) -> Bool { raceIDs.contains(id) }

    /// 已在清單內回 true；滿 `limit` 場回 false 不加入。
    @discardableResult
    func add(_ id: String) -> Bool {
        if raceIDs.contains(id) { return true }
        guard raceIDs.count < Self.limit else { return false }
        raceIDs.append(id)
        defaults.set(raceIDs, forKey: Keys.raceIDs)
        return true
    }

    func remove(_ id: String) {
        raceIDs.removeAll { $0 == id }
        defaults.set(raceIDs, forKey: Keys.raceIDs)
        wasUnannounced.remove(id)
    }
}

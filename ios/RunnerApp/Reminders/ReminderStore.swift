import Foundation

/// 使用者設了提醒的賽事（以 cid 為鍵），只存本機 UserDefaults。
@MainActor
final class ReminderStore: ObservableObject {
    /// 最多 20 場。每場最多 6 則（開報 3＋截止 2＋比賽前一天 1）；超過 iOS 上限時排程器保留最早的，其餘下次重排補上。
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

    /// 提醒時間（台北時間幾點），預設 9 點。改了之後要重排。
    @Published var hour: Int {
        didSet { defaults.set(hour, forKey: Keys.hour) }
    }

    /// 設提醒時的賽事名稱：賽事從資料中移除後，「我的提醒」仍看得出是哪一場。
    private var names: [String: String] {
        didSet { defaults.set(names, forKey: Keys.names) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let raceIDs = "reminders.raceIDs"
        static let wasUnannounced = "reminders.wasUnannounced"
        static let announcedSent = "reminders.announcedSent"
        static let hour = "reminders.hour"
        static let names = "reminders.names"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        raceIDs = defaults.stringArray(forKey: Keys.raceIDs) ?? []
        wasUnannounced = Set(defaults.stringArray(forKey: Keys.wasUnannounced) ?? [])
        announcedSent = Set(defaults.stringArray(forKey: Keys.announcedSent) ?? [])
        hour = defaults.object(forKey: Keys.hour) as? Int ?? ReminderPlanner.defaultHour
        names = defaults.dictionary(forKey: Keys.names) as? [String: String] ?? [:]
    }

    func name(for id: String) -> String? { names[id] }

    /// 補上清單內場次的名稱（1.0.1 以前設的提醒沒存名稱）。
    func rememberNames(from races: [Race]) {
        var updated = names
        for race in races where raceIDs.contains(race.id) { updated[race.id] = race.name }
        if updated != names { names = updated }
    }

    func contains(_ id: String) -> Bool { raceIDs.contains(id) }

    /// 已在清單內回 true；滿 `limit` 場回 false 不加入。
    @discardableResult
    func add(_ id: String, name: String? = nil) -> Bool {
        if raceIDs.contains(id) { return true }
        guard raceIDs.count < Self.limit else { return false }
        raceIDs.append(id)
        defaults.set(raceIDs, forKey: Keys.raceIDs)
        if let name { names[id] = name }
        return true
    }

    func remove(_ id: String) {
        raceIDs.removeAll { $0 == id }
        defaults.set(raceIDs, forKey: Keys.raceIDs)
        wasUnannounced.remove(id)
        names[id] = nil
    }
}

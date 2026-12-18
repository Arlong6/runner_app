import Foundation

/// 「我的提醒」分三組：還能報名或等開報的在前，報名已截止、等比賽的其次，比完或資料已移除的最後。
enum ReminderGroups {
    struct Result: Equatable {
        var active: [String] = []
        var awaitingRace: [String] = []
        var ended: [String] = []
    }

    static func make(ids: [String], races: [Race], now: Date) -> Result {
        let byID = Dictionary(races.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let today = TaipeiCalendar.calendar.startOfDay(for: now)
        let byStart: (String, String) -> Bool = { a, b in
            let ra = byID[a]!, rb = byID[b]!
            return (ra.start, ra.id) < (rb.start, rb.id)
        }
        var result = Result()
        var missing: [String] = []
        for id in ids {
            guard let race = byID[id] else { missing.append(id); continue }
            // 資料的 end 是比賽最後一天的隔天（不含）。
            if race.end <= today {
                result.ended.append(id)
            } else if signupPhase(of: race, today: now) == .closed {
                result.awaitingRace.append(id)
            } else {
                result.active.append(id)
            }
        }
        result.active.sort(by: byStart)
        result.awaitingRace.sort(by: byStart)
        result.ended.sort(by: byStart)
        result.ended += missing
        return result
    }
}

import Foundation

/// 小工具用：報名中、依截止日由近到遠的賽事。
enum ClosingSoon {
    static func pick(_ races: [Race], now: Date, limit: Int) -> [Race] {
        let open: [(Race, Date)] = races.compactMap { race in
            guard case .open(let closes?) = signupPhase(of: race, today: now) else { return nil }
            return (race, closes)
        }
        return open.sorted { $0.1 == $1.1 ? $0.0.start < $1.0.start : $0.1 < $1.1 }
            .prefix(limit)
            .map(\.0)
    }
}

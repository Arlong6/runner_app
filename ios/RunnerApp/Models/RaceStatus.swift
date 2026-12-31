import Foundation

enum SignupPhase: Equatable {
    case notYetOpen(opens: Date)
    case open(closes: Date?)
    case unannounced
    case closed
}

/// short <10K, tenK 10K–半馬, half 半馬以上（含到全馬之前）, full 全馬, ultra 超馬/時間制
enum DistanceGroup: Hashable {
    case ultra, full, half, tenK, short
}

enum TaipeiCalendar {
    static let timeZone = TimeZone(identifier: "Asia/Taipei")!

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }()

    /// 解析 `yyyy-MM-dd` 為台北時區當天 00:00。
    static func parse(_ string: String) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

private let closedKeywords = ["已截止", "結束", "額滿", "停辦"]

func signupPhase(of race: Race, today: Date) -> SignupPhase {
    let cal = TaipeiCalendar.calendar
    let todayStart = cal.startOfDay(for: today)

    // 「12-01截止」是截止日、不是已截止，不含任何關鍵字，故不會誤判。
    if closedKeywords.contains(where: { race.status.contains($0) }) { return .closed }
    if let deadline = race.deadline, deadline < todayStart { return .closed }
    if race.lastDay < todayStart { return .closed }

    if let opens = race.signupStart, opens > todayStart { return .notYetOpen(opens: opens) }
    if race.signupStart == nil, race.deadline == nil || race.status.contains("報名時間未定") {
        return .unannounced
    }
    return .open(closes: race.deadline)
}

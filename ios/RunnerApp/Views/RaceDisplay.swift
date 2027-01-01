import Foundation

/// 列表與詳情共用的報名狀態標籤。
enum SignupBadge: Equatable {
    case opens(Date)
    case open(daysLeft: Int?)
    /// 報名中，且截止提醒都已過（截止前 1 天、提醒時間之後）。
    case closingSoon
    /// 來源沒有報名日。official：有沒有主辦單位官網連結（決定標籤怎麼說）。
    case unannounced(official: Bool)
    case closed

    init(race: Race, now: Date, hour: Int = 9) {
        switch signupPhase(of: race, today: now) {
        case .notYetOpen(let opens):
            self = .opens(opens)
        case .open(let closes):
            guard let closes else { self = .open(daysLeft: nil); return }
            let cal = TaipeiCalendar.calendar
            if let lastReminderDay = cal.date(byAdding: .day, value: -1, to: closes),
               let lastReminder = cal.date(bySettingHour: hour, minute: 0, second: 0, of: lastReminderDay),
               now >= lastReminder {
                self = .closingSoon
            } else {
                let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: closes).day ?? 0
                self = .open(daysLeft: days)
            }
        case .unannounced:
            self = .unannounced(official: race.officialURL != nil)
        case .closed:
            self = .closed
        }
    }

    var text: String {
        switch self {
        case .opens(let d): return "\(RaceFormat.monthDay(d)) 開報"
        case .open(let days?): return "報名中，剩 \(days) 天"
        case .open(nil): return "報名中"
        case .closingSoon: return "即將截止"
        case .unannounced(official: true): return "報名資訊見官網"
        case .unannounced(official: false): return "未提供報名日期"
        case .closed: return "已截止"
        }
    }
}

extension DistanceGroup {
    static let ordered: [DistanceGroup] = [.short, .tenK, .half, .full, .ultra]

    var label: String {
        switch self {
        case .short: return "10K 以下"
        case .tenK: return "10K–半馬"
        case .half: return "半馬"
        case .full: return "全馬"
        case .ultra: return "超馬"
        }
    }
}

extension Race {
    /// 篩選用地區：「台」統一為「臺」，海外合為一組。
    var regionKey: String { regionGroup.replacingOccurrences(of: "台", with: "臺") }
}

struct RaceFilter: Equatable {
    var region: String?
    var distance: DistanceGroup?
    /// 賽事名稱搜尋字；空白視為沒有搜尋。
    var query: String = ""
    /// 預設隱藏已截止的賽事：打開 App 先看到報得了名的。
    var hideClosed = true

    /// 使用者自己設的篩選（預設的隱藏已截止不算）。
    var isActive: Bool { region != nil || distance != nil || !normalizedQuery.isEmpty || !hideClosed }

    /// 含「隱藏已截止」的完整判斷，列表用這個。
    func matches(_ race: Race, now: Date) -> Bool {
        if hideClosed, signupPhase(of: race, today: now) == .closed { return false }
        return matches(race)
    }

    func matches(_ race: Race) -> Bool {
        if let region, race.regionKey != region { return false }
        if let distance, !race.distanceGroups.contains(distance) { return false }
        let q = normalizedQuery
        if !q.isEmpty, !Self.normalize(race.name).contains(q) { return false }
        return true
    }

    private var normalizedQuery: String {
        Self.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 不分大小寫，「台」「臺」視為同一字。
    private static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "台", with: "臺")
    }

    /// 由北到南，海外最後。
    static let regionOrder = [
        "基隆市", "臺北市", "新北市", "桃園市", "新竹市", "新竹縣", "苗栗縣", "臺中市", "彰化縣",
        "南投縣", "雲林縣", "嘉義市", "嘉義縣", "臺南市", "高雄市", "屏東縣", "宜蘭縣", "花蓮縣",
        "臺東縣", "澎湖縣", "金門縣", "連江縣", "海外",
    ]

    static func regionOptions(for races: [Race]) -> [String] {
        let present = Set(races.map(\.regionKey))
        return regionOrder.filter(present.contains)
    }
}

/// 列表左側的日期方塊：月、日，下方是星期（多日賽事改顯示天數）。
struct DateTile: Equatable {
    let month: String
    let day: String
    let weekday: String
}

enum RaceFormat {
    private static let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    static func dateTile(_ race: Race) -> DateTile {
        let cal = TaipeiCalendar.calendar
        let c = cal.dateComponents([.month, .day, .weekday], from: race.start)
        // 資料的 end 是比賽最後一天的隔天（不含）。
        let days = cal.dateComponents([.day], from: race.start, to: race.end).day ?? 1
        let below = days > 1 ? "\(days) 天" : "週\(weekdays[c.weekday! - 1])"
        return DateTile(month: "\(c.month!)月", day: "\(c.day!)", weekday: below)
    }

    static func monthDay(_ date: Date) -> String {
        let c = TaipeiCalendar.calendar.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }

    private static func monthDayWeekday(_ date: Date) -> String {
        let w = TaipeiCalendar.calendar.component(.weekday, from: date)
        return "\(monthDay(date))（\(weekdays[w - 1])）"
    }

    /// 「2027/3/14（日）」；資料的 `end` 是隔天（不含），多日賽事顯示到最後一天。
    static func dateLine(_ race: Race) -> String {
        let cal = TaipeiCalendar.calendar
        let year = cal.component(.year, from: race.start)
        var line = "\(year)/\(monthDayWeekday(race.start))"
        if let lastDay = cal.date(byAdding: .day, value: -1, to: race.end), lastDay > race.start {
            line += " – \(monthDayWeekday(lastDay))"
        }
        return line
    }

    static func location(_ race: Race) -> String {
        let venue = race.venue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return venue.isEmpty ? race.place : "\(race.place)・\(venue)"
    }

    static func distances(_ race: Race, separator: String = " / ") -> String {
        race.distances.joined(separator: separator)
    }

    /// 來源資料常夾雜換行與大量空白（例如「公司\n      、      公司」）。
    /// 空白只在兩側都是英數字時保留一格（「Tokyo Marathon」），中文之間一律去掉。
    static func organizer(_ race: Race) -> String? {
        guard let raw = race.organizer else { return nil }
        var result = ""
        var pendingSpace = false
        for ch in raw {
            if ch.isWhitespace { pendingSpace = !result.isEmpty; continue }
            if pendingSpace, let last = result.last, last.isASCII, last.isLetter || last.isNumber,
               ch.isASCII, ch.isLetter || ch.isNumber {
                result.append(" ")
            }
            pendingSpace = false
            result.append(ch)
        }
        return result.isEmpty ? nil : result
    }

    static func signupRange(_ race: Race) -> String? {
        switch (race.signupStart, race.deadline) {
        case let (s?, d?): return "報名 \(monthDay(s)) – \(monthDay(d))"
        case let (s?, nil): return "報名 \(monthDay(s)) 起"
        case let (nil, d?): return "報名至 \(monthDay(d))"
        case (nil, nil): return nil
        }
    }

    static func staleBanner(updatedAt: Date?) -> String {
        guard let updatedAt else { return "目前顯示內附資料（離線）" }
        let c = TaipeiCalendar.calendar.dateComponents([.hour, .minute], from: updatedAt)
        return "資料更新於 \(monthDay(updatedAt)) \(String(format: "%02d:%02d", c.hour!, c.minute!))（離線）"
    }
}

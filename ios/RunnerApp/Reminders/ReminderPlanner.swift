import Foundation

enum NotificationKind: String {
    case opensIn3, opensIn1, opensToday, closesIn3, closesIn1, announced, raceEve
}

struct PlannedNotification: Equatable {
    let id: String          // "runner.<cid>.<kind>"
    let raceID: String
    let fireDate: Date
    let title: String
    let body: String
}

enum ReminderPlanner {
    /// 使用者沒改過時的提醒時間（台北時間幾點）。
    static let defaultHour = 9

    /// 依報名階段排出最多 3 則 `hour` 點（台北）提醒；過去的時間點略過。
    /// `announcedAlreadySent` 不影響輸出：「已公布」通知由 Task 5 決定是否加入 `announcement(for:now:)`。
    static func plan(for race: Race, now: Date, announcedAlreadySent: Bool,
                     hour: Int = defaultHour) -> [PlannedNotification] {
        let closes: Date?
        switch signupPhase(of: race, today: now) {
        case .unannounced, .closed: return []
        case .notYetOpen: closes = race.deadline
        case .open(let c): closes = c
        }
        // 開報與截止提醒一起排：開報後沒再開 App 也收得到截止提醒。
        var opening: [PlannedNotification] = []
        if let opens = race.signupStart {
            let md = monthDay(opens)
            opening = build(race, anchor: opens, now: now, hour: hour, [
                (-3, .opensIn3, "3 天後（\(md)）開放報名"),
                (-1, .opensIn1, "明天開放報名"),
                (0, .opensToday, "今天開放報名"),
            ])
        }
        guard let closes else { return opening }
        return opening + build(race, anchor: closes, now: now, hour: hour, [
            (-3, .closesIn3, "3 天後截止報名"),
            (-1, .closesIn1, "明天截止報名"),
        ])
    }

    /// 報名日未公布的賽事，比賽要在這麼多天之後才給設「公布時通知」。
    /// 更近的多半已在官網報名或抽籤完，資料來源只是沒寫，設了也等不到通知。
    static let unannouncedMinDaysAhead = 60

    /// 現在設提醒會不會有東西可排。已截止不行；報名日未公布要比賽夠遠（公布時會通知）；
    /// 其餘要看 `plan` 現在是否還排得出至少一則（例如即將截止已過截止前一天 09:00、或開放中但沒有截止日就排不出）。
    static func canSetReminder(for race: Race, now: Date, hour: Int = defaultHour) -> Bool {
        switch signupPhase(of: race, today: now) {
        case .closed: return false
        case .unannounced:
            let cal = TaipeiCalendar.calendar
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: race.start).day ?? 0
            return days > unannouncedMinDaysAhead
        case .notYetOpen, .open:
            return !plan(for: race, now: now, announcedAlreadySent: false, hour: hour).isEmpty
                || raceEve(for: race, now: now, hour: hour) != nil
        }
    }

    /// 賽事由「未公布」變為有日期時，立即（now + 5 秒）通知。
    static func announcement(for race: Race, now: Date) -> PlannedNotification {
        let body: String
        if let s = race.signupStart { body = "報名日期已公布：\(monthDay(s)) 開報" }
        else if let d = race.deadline { body = "報名日期已公布：\(monthDay(d)) 截止" }
        else { body = "報名日期已公布" }
        return make(race, .announced, now.addingTimeInterval(5), body)
    }

    /// 比賽前一天的提醒只排最近這麼多天內的賽事：太遠的會佔掉 60 則上限，開 App 或背景更新時再補排。
    static let raceEveWindowDays = 30

    /// 比賽前一天 `hour` 點提醒帶號碼布。不看報名狀態（報名截止後照樣提醒）；已過或比賽還太遠回 nil。
    static func raceEve(for race: Race, now: Date, hour: Int = defaultHour) -> PlannedNotification? {
        let cal = TaipeiCalendar.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: race.start).day ?? 0
        guard days <= raceEveWindowDays,
              let eve = cal.date(byAdding: .day, value: -1, to: race.start),
              let fire = cal.date(bySettingHour: hour, minute: 0, second: 0, of: eve),
              fire > now else { return nil }
        return make(race, .raceEve, fire, "明天比賽，記得帶號碼布、確認集合時間與交通")
    }

    private static func build(_ race: Race, anchor: Date, now: Date, hour: Int,
                              _ rules: [(Int, NotificationKind, String)]) -> [PlannedNotification] {
        let cal = TaipeiCalendar.calendar
        return rules.compactMap { offset, kind, body in
            guard let day = cal.date(byAdding: .day, value: offset, to: anchor),
                  let fire = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                  fire > now else { return nil }
            return make(race, kind, fire, body)
        }
    }

    private static func make(_ race: Race, _ kind: NotificationKind, _ fire: Date, _ body: String) -> PlannedNotification {
        PlannedNotification(id: "runner.\(race.id).\(kind.rawValue)", raceID: race.id,
                            fireDate: fire, title: race.name, body: body)
    }

    private static func monthDay(_ date: Date) -> String {
        let c = TaipeiCalendar.calendar.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }
}

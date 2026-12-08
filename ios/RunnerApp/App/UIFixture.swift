#if DEBUG
import Foundation
import UserNotifications

/// 只在 Debug 建置存在：用啟動參數把 App 帶到固定資料與固定「今天」，方便截圖與手動驗證。
///
///     -uiFixture                    使用下方測試資料，今天固定為 2026-12-10 08:00（台北）
///     -uiOffline                    載入失敗 → 顯示內附資料橫幅
///     -uiTab reminders|about        開在「我的提醒」或其「關於」頁
///     -uiDetail <cid>               開在某場詳情
///     -uiRegion <地區> -uiDistance <short|tenK|half|full|ultra>
///     -uiPrimer                     開啟通知說明頁
///     -uiAuth denied|authorized|notDetermined   覆寫權限狀態（不跳系統詢問）
///     -uiAutoRemind <cid>           啟動後對該場按「設提醒」，並在主控台印出待發通知
///     -uiStore                      商店截圖用：改用內附的真實快照、真實的今天（取代 -uiFixture 的測試資料）
///     -uiReminders <cid,cid,...>    -uiStore 時預先設好的提醒（-uiTab/-uiDetail/-uiRegion/-uiDistance/-uiAuth 一樣可用）
struct UIFixture {
    let tab: String?
    let detailID: String?
    let region: String?
    let distance: DistanceGroup?
    let showPrimer: Bool
    let autoRemindID: String?

    static let current: UIFixture? = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiFixture") || args.contains("-uiStore") else { return nil }
        func value(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let distance: DistanceGroup? = switch value("-uiDistance") ?? "" {
        case "short": .short
        case "tenK": .tenK
        case "half": .half
        case "full": .full
        case "ultra": .ultra
        default: nil
        }
        return UIFixture(tab: value("-uiTab"), detailID: value("-uiDetail"), region: value("-uiRegion"),
                         distance: distance, showPrimer: args.contains("-uiPrimer"),
                         autoRemindID: value("-uiAutoRemind"))
    }()

    static var isOffline: Bool { ProcessInfo.processInfo.arguments.contains("-uiOffline") }

    /// 商店截圖模式：真實資料（App 內附快照）＋真實日期。
    static var isStore: Bool { ProcessInfo.processInfo.arguments.contains("-uiStore") }

    static var storeReminderIDs: [String] {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-uiReminders"), i + 1 < args.count else { return [] }
        return args[i + 1].split(separator: ",").map(String.init)
    }

    static let storeJSON: Data = Bundle.main.url(forResource: "races-snapshot", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) } ?? Data("[]".utf8)

    static var authOverride: UNAuthorizationStatus? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-uiAuth"), i + 1 < args.count else { return nil }
        switch args[i + 1] {
        case "denied": return .denied
        case "authorized": return .authorized
        case "notDetermined": return .notDetermined
        default: return nil
        }
    }

    /// 2026-12-10 08:00 台北
    static let today: Date = {
        TaipeiCalendar.calendar.date(bySettingHour: 8, minute: 0, second: 0,
                                     of: TaipeiCalendar.parse("2026-12-10")!)!
    }()

    static let reminderIDs = ["fx-open", "fx-unannounced", "fx-closed", "fx-gone"]

    private struct Loader: RaceLoading {
        func load() async throws -> Data {
            if UIFixture.isOffline { throw URLError(.notConnectedToInternet) }
            return UIFixture.isStore ? UIFixture.storeJSON : UIFixture.racesJSON
        }
    }

    @MainActor
    static func makeModel() -> AppModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uiFixture")
        try? FileManager.default.removeItem(at: dir)
        let raceStore = RaceStore(loader: Loader(), cacheURL: dir.appendingPathComponent("races-cache.json"),
                                  snapshot: isStore ? storeJSON : racesJSON)
        let suite = "uiFixture"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let reminderStore = ReminderStore(defaults: defaults)
        (isStore ? storeReminderIDs : reminderIDs).forEach { reminderStore.add($0) }
        let scheduler = ReminderScheduler(center: SystemNotificationCenter(), store: reminderStore)
        let override = authOverride
        let request: () async -> Void = override == nil ? AppModel.requestSystemAuthorization : {}
        return AppModel(
            raceStore: raceStore, reminderStore: reminderStore, scheduler: scheduler,
            now: { isStore ? Date() : today }, submitRefreshRequest: { _ in },
            requestAuthorization: request,
            authorizationStatus: {
                if let override { return override }
                return await AppModel.systemAuthorizationStatus()
            })
    }

    static func logPending() async {
        let ids = await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier).sorted()
        print("[uiFixture] pendingIDs (\(ids.count)): \(ids)")
    }

    static let racesJSON = Data("""
    [
     {"cid":"fx-tomorrow","name":"2027 臺北城市馬拉松","start":"2027-03-14","end":"2027-03-15",
      "place":"臺北市","venue":"臺北市政府市民廣場","distances":["42.195K","21K","5K"],
      "signup_start":"2026-12-11","deadline":"2027-01-31","status":"01-31截止","organizer":"臺北市體育局",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=1"},
     {"cid":"fx-notyet","name":"2027 臺中花博半程馬拉松","start":"2027-02-28","end":"2027-03-01",
      "place":"台中市","venue":"后里森林園區","distances":["21K","10K"],
      "signup_start":"2026-12-20","deadline":"2027-02-10","status":"02-10截止","organizer":"臺中市政府運動局",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=2"},
     {"cid":"fx-open","name":"2027 高雄港灣國際馬拉松暨全國路跑錦標賽（測試資料）","start":"2027-01-17","end":"2027-01-18",
      "place":"高雄市","venue":"高雄國家體育場（世運主場館）","distances":["42.195K","21K","10K"],
      "signup_start":"2026-11-20","deadline":"2026-12-25","status":"12-25截止",
      "organizer":"高雄市政府運動發展局\\n                 、                 中華民國路跑協會",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=3"},
     {"cid":"fx-soon","name":"2026 新北河濱耶誕路跑","start":"2026-12-27","end":"2026-12-28",
      "place":"新北市","venue":"大都會公園","distances":["10K","5K"],
      "signup_start":"2026-11-01","deadline":"2026-12-10","status":"12-10截止","organizer":"新北市體育處",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=4"},
     {"cid":"fx-unannounced","name":"2027 宜蘭冬山河 50K 超級馬拉松","start":"2027-02-14","end":"2027-02-15",
      "place":"宜蘭縣","venue":"冬山河親水公園","distances":["50K","21K"],
      "signup_start":null,"deadline":null,"status":"報名時間未定","organizer":"宜蘭縣體育會",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=5"},
     {"cid":"fx-closed","name":"2026 臺南古都夜跑","start":"2026-12-20","end":"2026-12-21",
      "place":"臺南市","venue":"安平港濱","distances":["21K","10K","3K"],
      "signup_start":"2026-09-01","deadline":"2026-11-30","status":"已截止報名","organizer":"",
      "url":"https://running.biji.co/index.php?q=competition&act=info&cid=6"},
     {"cid":"fx-later","name":"2027 花東縱谷 12 小時超馬","start":"2027-05-09","end":"2027-05-10",
      "place":"花蓮縣","venue":"光復糖廠","distances":["12H"],
      "signup_start":"2027-02-01","deadline":"2027-03-31","status":"03-31截止","organizer":"花蓮縣政府",
      "url":"https://example.org/hualien"},
     {"cid":"fx-overseas","name":"2027 東京馬拉松","start":"2027-03-07","end":"2027-03-08",
      "place":"日本","venue":"東京都廳","distances":["42.195K"],
      "signup_start":"2026-08-01","deadline":"2026-08-31","status":"已截止報名","organizer":"Tokyo Marathon Foundation",
      "url":"https://www.marathon.tokyo/"}
    ]
    """.utf8)
}
#endif

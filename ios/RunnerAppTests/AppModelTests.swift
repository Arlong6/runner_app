import XCTest
import UserNotifications
@testable import RunnerApp

private final class Log: @unchecked Sendable { var events: [String] = [] }

private struct LoggingLoader: RaceLoading {
    let log: Log
    let data: Data
    func load() async throws -> Data { log.events.append("load"); return data }
}

private final class LoggingCenter: NotificationCenterProtocol, @unchecked Sendable {
    let log: Log
    var status: UNAuthorizationStatus = .authorized
    var pending: [String] = []
    init(log: Log) { self.log = log }
    func pendingIDs() async -> [String] { log.events.append("reschedule"); return pending }
    func remove(ids: [String]) { pending.removeAll { ids.contains($0) } }
    func add(_ n: PlannedNotification) async throws { pending.append(n.id) }
    func authorizationStatus() async -> UNAuthorizationStatus { status }
}

@MainActor
final class AppModelTests: XCTestCase {
    private var dir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private let log = Log()
    private var submitted: [Date] = []
    private let nowDate = TaipeiCalendar.parse("2026-12-10")!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suiteName = "AppModelTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func raceJSON(_ id: String, status: String = "", end: String = "2027-06-01") -> String {
        """
        {"cid":"\(id)","name":"R\(id)","start":"2027-06-01","end":"\(end)","place":"臺北市",
         "distances":["10K"],"status":"\(status)","signup_start":"2026-12-20","url":"https://example.com/\(id)"}
        """
    }

    private func makeModel(_ rows: [String], now: Date? = nil) -> AppModel {
        let data = Data("[\(rows.joined(separator: ","))]".utf8)
        let raceStore = RaceStore(loader: LoggingLoader(log: log, data: data),
                                  cacheURL: dir.appendingPathComponent("c.json"), snapshot: data)
        let reminders = ReminderStore(defaults: defaults)
        let scheduler = ReminderScheduler(center: center, store: reminders)
        let fixed = now ?? nowDate
        let grant = grantOnPrompt
        return AppModel(raceStore: raceStore, reminderStore: reminders, scheduler: scheduler,
                        now: { fixed }, submitRefreshRequest: { [unowned self] in self.submitted.append($0) },
                        requestAuthorization: { [log, center] in
                            log.events.append("authorize")
                            if center.status == .notDetermined { center.status = grant }
                        },
                        authorizationStatus: { [center] in center.status })
    }

    private lazy var center = LoggingCenter(log: log)
    /// 系統詢問時使用者的選擇（只在權限未決定時才會詢問）。
    private var grantOnPrompt: UNAuthorizationStatus = .authorized

    func testForegroundRefreshesThenReschedules() async {
        let model = makeModel([raceJSON("a")])
        await model.onLaunchOrForeground()
        XCTAssertEqual(log.events, ["load", "reschedule"])
    }

    func testBackgroundRefreshReschedulesNextRun() async {
        let model = makeModel([raceJSON("a")])
        await model.handleBackgroundRefresh()
        XCTAssertEqual(log.events, ["load", "reschedule"])
        XCTAssertEqual(submitted, [nowDate.addingTimeInterval(6 * 3600)])
    }

    func testToggleAddsAndRemoves() async {
        let model = makeModel([raceJSON("a")])
        let race = model.raceStore.races[0]
        let added = await model.toggleReminder(race)
        XCTAssertEqual(added, .added)
        XCTAssertTrue(model.reminderStore.contains("a"))
        let removed = await model.toggleReminder(race)
        XCTAssertEqual(removed, .removed)
        XCTAssertFalse(model.reminderStore.contains("a"))
    }

    func testToggleAddRequestsAuthorizationBeforeReschedule() async {
        let model = makeModel([raceJSON("a")])
        _ = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(log.events, ["authorize", "reschedule"])
    }

    func testToggleClosedRaceRejected() async {
        let model = makeModel([raceJSON("a", status: "已截止")])
        let result = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(result, .closed)
        XCTAssertFalse(model.reminderStore.contains("a"))
    }

    func testToggleWhenFullReturnsFull() async {
        let model = makeModel([raceJSON("extra")])
        for i in 0..<ReminderStore.limit { model.reminderStore.add("x\(i)") }
        let result = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(result, .full)
        XCTAssertFalse(model.reminderStore.contains("extra"))
    }

    // MARK: - 畫面上的設提醒流程

    func testFirstReminderWithUndeterminedPermissionShowsPrimerWithoutAdding() async {
        center.status = .notDetermined
        let model = makeModel([raceJSON("a")])
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertEqual(model.primerRace?.id, "a")
        XCTAssertFalse(model.reminderStore.contains("a"))
        XCTAssertFalse(log.events.contains("authorize"), "說明頁按「好」之前不可跳系統詢問")
    }

    func testConfirmPrimerAddsReminderAndAsksSystem() async {
        center.status = .notDetermined
        let model = makeModel([raceJSON("a")])
        await model.tapReminder(model.raceStore.races[0])
        await model.confirmPrimer()
        XCTAssertNil(model.primerRace)
        XCTAssertTrue(model.reminderStore.contains("a"))
        XCTAssertEqual(log.events, ["authorize", "reschedule"])
        XCTAssertEqual(model.authorization, .authorized)
        XCTAssertNil(model.notice)
    }

    func testDeniedPermissionStillRecordsReminderAndShowsSettingsHint() async {
        center.status = .denied
        let model = makeModel([raceJSON("a")])
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertNil(model.primerRace)
        XCTAssertTrue(model.reminderStore.contains("a"))
        XCTAssertEqual(model.notice, .denied)
        XCTAssertEqual(center.status, .denied, "不可再次觸發系統詢問")
    }

    func testDenyingAtSystemPromptShowsSettingsHint() async {
        center.status = .notDetermined
        grantOnPrompt = .denied
        let model = makeModel([raceJSON("a")])
        await model.tapReminder(model.raceStore.races[0])
        await model.confirmPrimer()
        XCTAssertTrue(model.reminderStore.contains("a"))
        XCTAssertEqual(model.notice, .denied)
    }

    func testTapWhenFullShowsNotice() async {
        let model = makeModel([raceJSON("extra")])
        for i in 0..<ReminderStore.limit { model.reminderStore.add("x\(i)") }
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertEqual(model.notice, .full)
    }

    func testTapOnRemindedRaceRemovesWithoutPrimer() async {
        center.status = .notDetermined
        let model = makeModel([raceJSON("a")])
        model.reminderStore.add("a")
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertFalse(model.reminderStore.contains("a"))
        XCTAssertNil(model.primerRace)
    }

    func testRemoveReminderByIDWorksForRemovedRaceData() async {
        let model = makeModel([raceJSON("a")])
        model.reminderStore.add("gone")
        await model.removeReminder(id: "gone")
        XCTAssertFalse(model.reminderStore.contains("gone"))
    }

    /// 手動驗證腳本的單元版：明天開報的賽事，早上 8 點設提醒 → 開報 2 則（今天 09:00、明天 09:00）
    /// ＋截止 2 則（1.0.2 起開報與截止一起排）。
    func testRaceOpeningTomorrowSchedulesTwoPending() async {
        let row = """
        {"cid":"t","name":"T","start":"2027-03-14","end":"2027-03-15","place":"臺北市",
         "distances":["42.195K"],"status":"","signup_start":"2026-12-11","deadline":"2027-01-31",
         "url":"https://example.com/t"}
        """
        let eightAM = TaipeiCalendar.calendar.date(bySettingHour: 8, minute: 0, second: 0, of: nowDate)!
        let model = makeModel([row], now: eightAM)
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertEqual(center.pending.sorted(), ["runner.t.closesIn1", "runner.t.closesIn3",
                                                 "runner.t.opensIn1", "runner.t.opensToday"])
    }

    // MARK: - I2 來不及設提醒

    private func rowJSON(_ id: String, signup: String?, deadline: String?) -> String {
        let ss = signup.map { ",\"signup_start\":\"\($0)\"" } ?? ""
        let dl = deadline.map { ",\"deadline\":\"\($0)\"" } ?? ""
        return """
        {"cid":"\(id)","name":"R\(id)","start":"2027-06-01","end":"2027-06-01","place":"臺北市",
         "distances":["10K"],"status":""\(ss)\(dl),"url":"https://example.com/\(id)"}
        """
    }

    func testToggleClosingSoonPastLastReminderReturnsTooLate() async {
        // now = 12-10 00:00，截止 12-10：截止前一天 09:00 已過，沒有任何可排的時間。
        let model = makeModel([rowJSON("late", signup: "2026-12-01", deadline: "2026-12-10")])
        let result = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(result, .tooLate)
        XCTAssertFalse(model.reminderStore.contains("late"))
        XCTAssertEqual(log.events, [], "不問權限、不重排")
    }

    func testToggleOpenWithoutDeadlineReturnsTooLate() async {
        let model = makeModel([rowJSON("nodl", signup: "2026-12-01", deadline: nil)])
        let result = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(result, .tooLate)
        XCTAssertFalse(model.reminderStore.contains("nodl"))
    }

    func testTapTooLateShowsNoPrimerNorPrompt() async {
        center.status = .notDetermined
        let model = makeModel([rowJSON("late", signup: "2026-12-01", deadline: "2026-12-10")])
        await model.tapReminder(model.raceStore.races[0])
        XCTAssertNil(model.primerRace)
        XCTAssertFalse(log.events.contains("authorize"))
        XCTAssertFalse(model.reminderStore.contains("late"))
        XCTAssertEqual(center.status, .notDetermined)
    }

    func testUnannouncedRaceStillAllowed() async {
        let model = makeModel([rowJSON("unann", signup: nil, deadline: nil)])
        let race = model.raceStore.races[0]
        XCTAssertTrue(ReminderPlanner.canSetReminder(for: race, now: nowDate))
        let result = await model.toggleReminder(race)
        XCTAssertEqual(result, .added)
    }

    func testAlreadyRemindedTooLateRaceCanStillBeRemoved() async {
        let model = makeModel([rowJSON("late", signup: "2026-12-01", deadline: "2026-12-10")])
        model.reminderStore.add("late")
        let result = await model.toggleReminder(model.raceStore.races[0])
        XCTAssertEqual(result, .removed)
    }

    func testForegroundRefreshesAuthorization() async {
        center.status = .denied
        let model = makeModel([raceJSON("a")])
        await model.onLaunchOrForeground()
        XCTAssertEqual(model.authorization, .denied)
    }
}

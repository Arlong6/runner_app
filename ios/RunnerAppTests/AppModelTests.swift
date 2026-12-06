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
    init(log: Log) { self.log = log }
    func pendingIDs() async -> [String] { log.events.append("reschedule"); return [] }
    func remove(ids: [String]) {}
    func add(_ n: PlannedNotification) async throws {}
    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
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

    private func makeModel(_ rows: [String]) -> AppModel {
        let data = Data("[\(rows.joined(separator: ","))]".utf8)
        let raceStore = RaceStore(loader: LoggingLoader(log: log, data: data),
                                  cacheURL: dir.appendingPathComponent("c.json"), snapshot: data)
        let reminders = ReminderStore(defaults: defaults)
        let scheduler = ReminderScheduler(center: LoggingCenter(log: log), store: reminders)
        let fixed = nowDate
        return AppModel(raceStore: raceStore, reminderStore: reminders, scheduler: scheduler,
                        now: { fixed }, submitRefreshRequest: { [unowned self] in self.submitted.append($0) },
                        requestAuthorization: { [log] in log.events.append("authorize") })
    }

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
}

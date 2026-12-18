import XCTest
import UserNotifications
@testable import RunnerApp

private final class FakeCenter: NotificationCenterProtocol, @unchecked Sendable {
    var status: UNAuthorizationStatus = .authorized
    var pending: [String: PlannedNotification] = [:]
    var otherIDs: Set<String> = []

    var ourIDs: [String] { pending.keys.sorted() }

    func pendingIDs() async -> [String] {
        await Task.yield()
        return Array(pending.keys) + Array(otherIDs)
    }

    func remove(ids: [String]) {
        for id in ids {
            pending[id] = nil
            otherIDs.remove(id)
        }
    }

    func add(_ n: PlannedNotification) async throws {
        await Task.yield()
        pending[n.id] = n
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await Task.yield()
        return status
    }
}

@MainActor
final class ReminderSchedulerTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ReminderStore!
    private var center: FakeCenter!
    private var scheduler: ReminderScheduler!

    override func setUp() async throws {
        suiteName = "ReminderSchedulerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        store = ReminderStore(defaults: defaults)
        center = FakeCenter()
        scheduler = ReminderScheduler(center: center, store: store)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }
    private func at(_ s: String, _ hour: Int) -> Date {
        TaipeiCalendar.calendar.date(byAdding: .hour, value: hour, to: day(s))!
    }
    private func race(_ id: String, signup: String? = nil, deadline: String? = nil) -> Race {
        Race(id: id, name: "賽事\(id)", start: day("2027-06-01"), end: day("2027-06-01"), place: "臺北市",
             signupStart: signup.map(day), deadline: deadline.map(day),
             url: URL(string: "https://example.com")!)
    }

    func testRescheduleReplacesChangedDates() async {
        store.add("c1")
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: at("2026-12-10", 12))
        XCTAssertEqual(center.pending.values.map(\.fireDate).sorted(),
                       [at("2026-12-17", 9), at("2026-12-19", 9), at("2026-12-20", 9)])

        await scheduler.reschedule(races: [race("c1", signup: "2026-12-25")], now: at("2026-12-10", 12))
        XCTAssertEqual(center.pending.values.map(\.fireDate).sorted(),
                       [at("2026-12-22", 9), at("2026-12-24", 9), at("2026-12-25", 9)])
        XCTAssertEqual(center.ourIDs, ["runner.c1.opensIn1", "runner.c1.opensIn3", "runner.c1.opensToday"])
    }

    func testMissingRaceIsUnscheduled() async {
        store.add("c1")
        store.add("c2")
        let now = at("2026-12-10", 12)
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20"), race("c2", deadline: "2026-12-30")], now: now)
        XCTAssertTrue(center.ourIDs.contains("runner.c2.closesIn3"))

        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: now)
        XCTAssertFalse(center.ourIDs.contains { $0.hasPrefix("runner.c2.") })
        XCTAssertEqual(center.ourIDs.count, 3)
        XCTAssertEqual(store.raceIDs, ["c1", "c2"], "store keeps the race; UI shows it")
    }

    /// I3: 觸發用的日期元件要帶西曆與台北時區，不能依裝置曆法（民國/日本/佛曆）解讀。
    func testCalendarTriggerCarriesGregorianCalendarAndTaipeiZone() throws {
        let n = PlannedNotification(id: "runner.c1.closesIn1", raceID: "c1",
                                    fireDate: at("2026-12-20", 9), title: "t", body: "b")
        let trigger = try XCTUnwrap(SystemNotificationCenter.trigger(for: n) as? UNCalendarNotificationTrigger)
        let comps = trigger.dateComponents
        XCTAssertEqual(comps.calendar?.identifier, .gregorian)
        XCTAssertEqual(comps.calendar?.timeZone.identifier, "Asia/Taipei")
        XCTAssertEqual(comps.timeZone?.identifier, "Asia/Taipei")
        XCTAssertEqual([comps.year, comps.month, comps.day, comps.hour, comps.minute], [2026, 12, 20, 9, 0])
    }

    /// M1: 移除提醒時一併清掉 wasUnannounced，避免之後重新設提醒誤發「已公布」。
    func testRemoveClearsWasUnannounced() {
        store.add("c1")
        store.wasUnannounced.insert("c1")
        store.wasUnannounced.insert("c2")
        store.remove("c1")
        XCTAssertEqual(store.wasUnannounced, ["c2"])
        let reloaded = ReminderStore(defaults: defaults)
        XCTAssertEqual(reloaded.wasUnannounced, ["c2"])
    }

    func testDeniedAuthorizationSchedulesNothing() async {
        store.add("c1")
        center.pending["runner.old.opensIn1"] = PlannedNotification(
            id: "runner.old.opensIn1", raceID: "old", fireDate: at("2026-12-20", 9), title: "t", body: "b")
        center.otherIDs = ["other.app.1"]
        center.status = .denied
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: at("2026-12-10", 12))
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(center.otherIDs, ["other.app.1"])
    }

    func testUnannouncedRecordedWhileDeniedThenAnnouncedAfterEnabling() async {
        // 沒開通知時設了「未公布」的賽事；之後日期公布、使用者也開了通知 → 要收到「已公布」。
        store.add("c1")
        center.status = .denied
        let now = at("2026-12-10", 12)
        await scheduler.reschedule(races: [race("c1")], now: now)
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(store.wasUnannounced, ["c1"])

        center.status = .authorized
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: now)
        XCTAssertNotNil(center.pending["runner.c1.announced"])
    }

    func testAnnouncementSentOnce() async {
        store.add("c1")
        let now = at("2026-12-10", 12)
        await scheduler.reschedule(races: [race("c1")], now: now)
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(store.wasUnannounced, ["c1"])

        let dated = race("c1", signup: "2026-12-20")
        await scheduler.reschedule(races: [dated], now: now)
        XCTAssertEqual(center.pending["runner.c1.announced"]?.fireDate, now.addingTimeInterval(5))
        XCTAssertEqual(center.ourIDs.count, 4)
        XCTAssertEqual(store.announcedSent, ["c1"])

        // 通知送出後不再待發；之後重排不再發第二次。
        center.pending["runner.c1.announced"] = nil
        await scheduler.reschedule(races: [dated], now: now.addingTimeInterval(60))
        XCTAssertNil(center.pending["runner.c1.announced"])
        XCTAssertEqual(center.ourIDs.count, 3)

        // 狀態存進 UserDefaults，重開 App 後仍在。
        let reloaded = ReminderStore(defaults: defaults)
        XCTAssertEqual(reloaded.wasUnannounced, ["c1"])
        XCTAssertEqual(reloaded.announcedSent, ["c1"])
    }

    func testPendingAnnouncementSurvivesQuickReschedule() async {
        store.add("c1")
        let now = at("2026-12-10", 12)
        await scheduler.reschedule(races: [race("c1")], now: now)
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: now)
        // 5 秒內（尚未送出）又重排：「已公布」不能被撤掉。
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: now.addingTimeInterval(2))
        XCTAssertNotNil(center.pending["runner.c1.announced"])
    }

    func testLimitTwentyRaces() {
        for i in 0..<ReminderStore.limit { XCTAssertTrue(store.add("c\(i)")) }
        XCTAssertFalse(store.add("c20"))
        XCTAssertTrue(store.add("c0"), "already added is not a failure")
        XCTAssertEqual(store.raceIDs.count, 20)
        store.remove("c3")
        XCTAssertTrue(store.add("c20"))
        XCTAssertEqual(ReminderStore(defaults: defaults).raceIDs.count, 20)
    }

    func testNeverExceedsSixtyPending() async {
        let ids = (0..<20).map { "c\($0)" }
        ids.forEach { store.add($0) }
        let now = at("2026-12-10", 12)
        await scheduler.reschedule(races: ids.map { race($0) }, now: now)
        // 20 場都同時公布：20 則「已公布」+ 60 則提醒 = 80，要截成 60。
        let dated = ids.enumerated().map { i, id in
            race(id, signup: String(format: "2026-12-%02d", 15 + i % 10))
        }
        await scheduler.reschedule(races: dated, now: now)
        XCTAssertEqual(center.pending.count, 60)
        XCTAssertEqual(center.ourIDs.filter { $0.hasSuffix(".announced") }.count, 20)
        let kept = center.pending.values.filter { !$0.id.hasSuffix(".announced") }.map(\.fireDate)
        let all = dated.flatMap { ReminderPlanner.plan(for: $0, now: now, announcedAlreadySent: false) }
        let dropped = all.filter { center.pending[$0.id] == nil }.map(\.fireDate)
        XCTAssertEqual(dropped.count, 20)
        XCTAssertLessThanOrEqual(kept.max()!, dropped.min()!)
    }

    func testDoesNotTouchOtherAppsNotifications() async {
        store.add("c1")
        center.otherIDs = ["other.app.1", "dayword.daily.0_9"]
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: at("2026-12-10", 12))
        XCTAssertEqual(center.otherIDs, ["other.app.1", "dayword.daily.0_9"])
        XCTAssertEqual(center.ourIDs.count, 3)
    }

    /// 1.0.2：報名截止後，比賽前一天的提醒照樣排。
    func testRaceEveScheduledEvenAfterSignupClosed() async {
        store.add("c1")
        let closed = Race(id: "c1", name: "賽事c1", start: day("2027-01-05"), end: day("2027-01-06"),
                          place: "臺北市", signupStart: day("2026-10-01"), deadline: day("2026-11-01"),
                          url: URL(string: "https://example.com")!)
        await scheduler.reschedule(races: [closed], now: at("2026-12-18", 12))
        XCTAssertEqual(center.ourIDs, ["runner.c1.raceEve"])
        XCTAssertEqual(center.pending["runner.c1.raceEve"]?.fireDate, at("2027-01-04", 9))
    }

    /// 1.0.2：使用者改了提醒時間，重排時全部改用新的時間。
    func testRescheduleUsesStoreHour() async {
        store.add("c1")
        store.hour = 20
        await scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: at("2026-12-10", 12))
        XCTAssertEqual(center.pending.values.map(\.fireDate).sorted(),
                       [at("2026-12-17", 20), at("2026-12-19", 20), at("2026-12-20", 20)])
    }

    func testOverlappingReschedulesNeverMix() async {
        store.add("c1")
        let now = at("2026-12-10", 12)
        async let a: Void = scheduler.reschedule(races: [race("c1", signup: "2026-12-20")], now: now)
        async let b: Void = scheduler.reschedule(races: [race("c1", deadline: "2026-12-30")], now: now)
        async let c: Void = scheduler.reschedule(races: [race("c1", signup: "2026-12-25")], now: now)
        _ = await (a, b, c)
        // 三組參數只能整組套用其中一組，不能混到兩組的通知。
        let options = [
            [at("2026-12-17", 9), at("2026-12-19", 9), at("2026-12-20", 9)],
            [at("2026-12-27", 9), at("2026-12-29", 9)],
            [at("2026-12-22", 9), at("2026-12-24", 9), at("2026-12-25", 9)],
        ]
        XCTAssertTrue(options.contains(center.pending.values.map(\.fireDate).sorted()))
    }
}

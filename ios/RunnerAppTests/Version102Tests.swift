import XCTest
@testable import RunnerApp

/// 1.0.2：列表隱藏已截止、提醒分組、移除的賽事保留名稱、鈴鐺一致、比賽前一天提醒、自選提醒時間。
@MainActor
final class Version102Tests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "Version102Tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }
    private func at(_ s: String, _ hour: Int) -> Date {
        TaipeiCalendar.calendar.date(byAdding: .hour, value: hour, to: day(s))!
    }
    private func race(_ id: String, start: String = "2027-03-14", signup: String? = "2026-12-01",
                      deadline: String? = "2027-01-10") -> Race {
        let s = day(start)
        return Race(id: id, name: "賽事\(id)", start: s,
                    end: TaipeiCalendar.calendar.date(byAdding: .day, value: 1, to: s)!, place: "臺北市",
                    signupStart: signup.map(day), deadline: deadline.map(day),
                    url: URL(string: "https://example.com/\(id)")!)
    }

    // MARK: - 1. 列表預設隱藏已截止

    func testFilterHidesClosedRacesByDefault() {
        let now = at("2026-12-18", 12)
        let open = race("open")
        let closed = race("closed", signup: "2026-10-01", deadline: "2026-11-01")
        let f = RaceFilter()
        XCTAssertTrue(f.matches(open, now: now))
        XCTAssertFalse(f.matches(closed, now: now))
        XCTAssertFalse(f.isActive, "預設的隱藏已截止不算使用者設的篩選")
    }

    func testFilterCanShowClosedRaces() {
        let now = at("2026-12-18", 12)
        var f = RaceFilter()
        f.hideClosed = false
        XCTAssertTrue(f.matches(race("closed", signup: "2026-10-01", deadline: "2026-11-01"), now: now))
        XCTAssertTrue(f.isActive)
    }

    func testFilterStillAppliesRegionWithNow() {
        let f = RaceFilter(region: "高雄市")
        XCTAssertFalse(f.matches(race("open"), now: at("2026-12-18", 12)))
    }

    // MARK: - 2. 資料移除後仍顯示賽事名稱

    func testStoreRemembersNameAndClearsOnRemove() {
        let store = ReminderStore(defaults: defaults)
        store.add("c1", name: "2027 田中馬拉松")
        XCTAssertEqual(ReminderStore(defaults: defaults).name(for: "c1"), "2027 田中馬拉松")
        store.remove("c1")
        XCTAssertNil(ReminderStore(defaults: defaults).name(for: "c1"))
    }

    func testStoreBackfillsNamesOnlyForReminderRaces() {
        let store = ReminderStore(defaults: defaults)
        store.add("c1")
        store.rememberNames(from: [race("c1"), race("c2")])
        XCTAssertEqual(store.name(for: "c1"), "賽事c1")
        XCTAssertNil(store.name(for: "c2"))
        XCTAssertEqual(ReminderStore(defaults: defaults).name(for: "c1"), "賽事c1")
    }

    // MARK: - 3. 我的提醒分組

    func testReminderGroupsPutActionableFirstAndEndedLast() {
        let now = at("2026-12-18", 12)
        let races = [
            race("late", start: "2027-04-01"),
            race("soon", start: "2027-02-01"),
            race("closedWaiting", start: "2027-01-05", signup: "2026-10-01", deadline: "2026-11-01"),
            race("finished", start: "2026-12-10", signup: "2026-10-01", deadline: "2026-11-01"),
        ]
        let g = ReminderGroups.make(ids: ["late", "gone", "finished", "closedWaiting", "soon"], races: races, now: now)
        XCTAssertEqual(g.active, ["soon", "late"])
        XCTAssertEqual(g.awaitingRace, ["closedWaiting"])
        XCTAssertEqual(g.ended, ["finished", "gone"])
    }

    // MARK: - 4. 鈴鐺一致：排不出提醒就不顯示

    func testBellShownOnlyWhenOnOrSettable() {
        XCTAssertTrue(RaceRow.showsBell(isOn: true, canSet: false))
        XCTAssertTrue(RaceRow.showsBell(isOn: false, canSet: true))
        XCTAssertFalse(RaceRow.showsBell(isOn: false, canSet: false))
    }

    // MARK: - 5. 比賽前一天提醒

    func testRaceEveFiresDayBeforeAtReminderHour() throws {
        let n = try XCTUnwrap(ReminderPlanner.raceEve(for: race("c1"), now: at("2027-03-01", 12), hour: 20))
        XCTAssertEqual(n.id, "runner.c1.raceEve")
        XCTAssertEqual(n.fireDate, at("2027-03-13", 20))
        XCTAssertTrue(n.body.contains("明天比賽"))
    }

    func testRaceEveOnlyWithinThirtyDays() {
        // 太遠的先不排，避免佔掉 60 則上限；開 App 或背景更新時會補排。
        XCTAssertNil(ReminderPlanner.raceEve(for: race("c1"), now: at("2027-02-10", 12), hour: 9))
        XCTAssertNotNil(ReminderPlanner.raceEve(for: race("c1"), now: at("2027-02-12", 12), hour: 9))
    }

    func testRaceEveSkippedWhenAlreadyPast() {
        XCTAssertNil(ReminderPlanner.raceEve(for: race("c1", start: "2026-12-19"), now: at("2026-12-18", 21), hour: 20))
    }

    // MARK: - 6. 自選提醒時間

    func testPlanUsesChosenHour() {
        let r = race("c1", signup: "2026-12-25", deadline: "2027-01-10")
        let fires = ReminderPlanner.plan(for: r, now: at("2026-12-18", 12), announcedAlreadySent: false, hour: 20)
            .map(\.fireDate)
        // 開報 3 則＋截止 2 則（1.0.2 起一起排），全部用 20:00
        XCTAssertEqual(fires, [at("2026-12-22", 20), at("2026-12-24", 20), at("2026-12-25", 20),
                               at("2027-01-07", 20), at("2027-01-09", 20)])
    }

    func testCanSetReminderRespectsChosenHour() {
        // 截止前一天 12:00：早上 9 點的提醒已過，晚上 8 點的還來得及。
        let r = race("c1", signup: "2026-12-01", deadline: "2026-12-19")
        let now = at("2026-12-18", 12)
        XCTAssertFalse(ReminderPlanner.canSetReminder(for: r, now: now, hour: 9))
        XCTAssertTrue(ReminderPlanner.canSetReminder(for: r, now: now, hour: 20))
    }

    func testStorePersistsReminderHourDefaultNine() {
        let store = ReminderStore(defaults: defaults)
        XCTAssertEqual(store.hour, 9)
        store.hour = 20
        XCTAssertEqual(ReminderStore(defaults: defaults).hour, 20)
    }
}

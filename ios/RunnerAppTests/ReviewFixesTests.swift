import XCTest
@testable import RunnerApp

/// 12/31 code review 找到的 App 端問題（1.0.2）。
@MainActor
final class ReviewFixesTests: XCTestCase {
    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }
    private func at(_ s: String, _ hour: Int) -> Date {
        TaipeiCalendar.calendar.date(byAdding: .hour, value: hour, to: day(s))!
    }
    private func race(start: String = "2027-06-01", end: String = "2027-06-02", signup: String? = nil,
                      deadline: String? = nil) -> Race {
        Race(id: "c1", name: "測試路跑", start: day(start), end: day(end), place: "臺北市",
             signupStart: signup.map(day), deadline: deadline.map(day),
             url: URL(string: "https://example.com")!)
    }

    // 1. 開報提醒還沒響完時，截止提醒也要一起排（不開 App 也收得到）。
    func testOpeningAndClosingRemindersScheduledTogether() {
        let plan = ReminderPlanner.plan(for: race(signup: "2026-12-20", deadline: "2027-01-31"),
                                        now: at("2026-12-10", 12), announcedAlreadySent: true)
        XCTAssertEqual(plan.map(\.id), ["runner.c1.opensIn3", "runner.c1.opensIn1", "runner.c1.opensToday",
                                        "runner.c1.closesIn3", "runner.c1.closesIn1"])
    }

    // 2. 截止提醒都過了，但比賽前一天提醒還排得到 → 仍可設提醒。
    func testCanSetReminderWhenOnlyRaceEveRemains() {
        let r = race(start: "2026-12-20", end: "2026-12-21", signup: "2026-12-01", deadline: "2026-12-11")
        let now = at("2026-12-10", 10)   // 截止前 1 天 09:00 已過
        XCTAssertTrue(ReminderPlanner.plan(for: r, now: now, announcedAlreadySent: true).isEmpty)
        XCTAssertTrue(ReminderPlanner.canSetReminder(for: r, now: now))
    }

    // 2 的對照：截止提醒都過了、比賽又在 30 天之後（比賽前一天提醒還不排）→ 不能設、沒鈴鐺。
    func testNoBellWhenNothingCanBeScheduled() {
        let r = race(start: "2027-02-20", end: "2027-02-21", signup: "2026-12-01", deadline: "2026-12-11")
        let now = at("2026-12-10", 10)
        XCTAssertFalse(ReminderPlanner.canSetReminder(for: r, now: now))
        XCTAssertFalse(RaceRow.showsBell(isOn: false, canSet: false))
    }

    // 3. 單日賽（end 是隔天）比完的隔天就算結束，不再留在列表。
    func testSingleDayRaceFinishedOnNextDay() async {
        let r = race(start: "2026-12-25", end: "2026-12-26", signup: "2026-12-01", deadline: "2027-01-10")
        XCTAssertEqual(r.lastDay, day("2026-12-25"))
        XCTAssertEqual(signupPhase(of: r, today: day("2026-12-26")), .closed)
        XCTAssertNotEqual(signupPhase(of: r, today: day("2026-12-25")), .closed)

        let json = Data("""
        [{"cid":"c1","name":"R","start":"2026-12-25","end":"2026-12-26","place":"臺北市","url":"https://example.com"}]
        """.utf8)
        let store = RaceStore(loader: FailingLoader(), cacheURL: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString), snapshot: json)
        XCTAssertEqual(store.upcoming(today: day("2026-12-25")).map(\.id), ["c1"])
        XCTAssertEqual(store.upcoming(today: day("2026-12-26")).map(\.id), [])
    }

    // 4. 小工具與 App 共用容錯解碼：一列壞掉不能讓整份變空。
    func testDecodeListSkipsBrokenRows() throws {
        let json = Data("""
        [{"cid":"ok","name":"R","start":"2027-01-01","end":"2027-01-02","place":"臺北市","url":"https://example.com"},
         {"cid":"bad","name":"R","start":"不是日期","end":"2027-01-02","place":"臺北市"}]
        """.utf8)
        XCTAssertEqual(try Race.decodeList(json).map(\.id), ["ok"])
    }

    // 5. 「即將截止」跟著使用者設的提醒時間。
    func testClosingSoonBadgeFollowsReminderHour() {
        let r = race(signup: "2026-12-01", deadline: "2026-12-20")
        let now = at("2026-12-19", 10)
        XCTAssertEqual(SignupBadge(race: r, now: now, hour: 9), .closingSoon)
        XCTAssertEqual(SignupBadge(race: r, now: now, hour: 20), .open(daysLeft: 1))
    }
}

private struct FailingLoader: RaceLoading {
    func load() async throws -> Data { throw URLError(.notConnectedToInternet) }
}

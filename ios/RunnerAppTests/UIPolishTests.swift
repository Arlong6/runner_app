import XCTest
@testable import RunnerApp

/// 介面改版：第一次開啟的歡迎畫面、列表左側的日期方塊。
@MainActor
final class UIPolishTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "UIPolishTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func race(start: String, end: String) -> Race {
        Race(id: "1", name: "R", start: TaipeiCalendar.parse(start)!, end: TaipeiCalendar.parse(end)!,
             place: "臺北市", url: URL(string: "https://example.com")!)
    }

    // MARK: - 歡迎畫面

    func testWelcomeShownOnFirstLaunchOnly() {
        let welcome = WelcomeState(defaults: defaults)
        XCTAssertTrue(welcome.shouldShow)
        welcome.markSeen()
        XCTAssertFalse(welcome.shouldShow)
        XCTAssertFalse(WelcomeState(defaults: defaults).shouldShow, "重開 App 不再顯示")
    }

    func testWelcomeSkippedForExistingUsersWithReminders() {
        // 1.0.x 已在用的人（已設過提醒）不用再看歡迎畫面。
        defaults.set(["c1"], forKey: "reminders.raceIDs")
        XCTAssertFalse(WelcomeState(defaults: defaults).shouldShow)
    }

    // MARK: - 日期方塊

    func testDateTileShowsMonthDayAndWeekday() {
        let tile = RaceFormat.dateTile(race(start: "2027-01-23", end: "2027-01-24"))
        XCTAssertEqual(tile.month, "1月")
        XCTAssertEqual(tile.day, "23")
        XCTAssertEqual(tile.weekday, "週六")
    }

    func testDateTileMarksMultiDayRace() {
        let tile = RaceFormat.dateTile(race(start: "2027-02-19", end: "2027-02-22"))
        XCTAssertEqual(tile.day, "19")
        XCTAssertEqual(tile.weekday, "3 天")
    }
}

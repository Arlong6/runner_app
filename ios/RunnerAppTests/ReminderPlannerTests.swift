import XCTest
@testable import RunnerApp

final class ReminderPlannerTests: XCTestCase {
    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }
    private func at(_ s: String, _ hour: Int, _ minute: Int = 0) -> Date {
        TaipeiCalendar.calendar.date(byAdding: DateComponents(hour: hour, minute: minute), to: day(s))!
    }
    private func race(signup: String? = nil, deadline: String? = nil, status: String = "",
                      end: String = "2027-06-01") -> Race {
        Race(id: "c1", name: "測試路跑", start: day(end), end: day(end), place: "臺北市",
             signupStart: signup.map(day), deadline: deadline.map(day), status: status,
             url: URL(string: "https://example.com")!)
    }

    func testNotYetOpenThreeNotifications() {
        let plan = ReminderPlanner.plan(for: race(signup: "2026-12-20"), now: at("2026-12-10", 12), announcedAlreadySent: true)
        XCTAssertEqual(plan.map(\.fireDate), [at("2026-12-17", 9), at("2026-12-19", 9), at("2026-12-20", 9)])
        XCTAssertEqual(plan.map(\.id), ["runner.c1.opensIn3", "runner.c1.opensIn1", "runner.c1.opensToday"])
        XCTAssertEqual(plan.map(\.body), ["3 天後（12/20）開放報名", "明天開放報名", "今天開放報名"])
        XCTAssertEqual(plan[0].title, "測試路跑")
        XCTAssertEqual(plan[0].raceID, "c1")
    }

    func testSetLateOnlyRemainingAndThenDeadline() {
        let r = race(signup: "2026-12-20", deadline: "2027-01-31")
        let late = ReminderPlanner.plan(for: r, now: at("2026-12-18", 10), announcedAlreadySent: false)
        // 開報提醒與截止提醒一起排（12/31 review：原本只排開報，不開 App 就收不到截止提醒）
        XCTAssertEqual(late.map(\.fireDate), [at("2026-12-19", 9), at("2026-12-20", 9),
                                              at("2027-01-28", 9), at("2027-01-30", 9)])
        let open = ReminderPlanner.plan(for: r, now: day("2026-12-21"), announcedAlreadySent: false)
        XCTAssertEqual(open.map(\.fireDate), [at("2027-01-28", 9), at("2027-01-30", 9)])
        XCTAssertEqual(open.map(\.id), ["runner.c1.closesIn3", "runner.c1.closesIn1"])
        XCTAssertEqual(open.map(\.body), ["3 天後截止報名", "明天截止報名"])
    }

    func testOpenWithoutDeadlineIsEmpty() {
        let r = race(signup: "2026-12-01")
        XCTAssertTrue(ReminderPlanner.plan(for: r, now: day("2026-12-06"), announcedAlreadySent: false).isEmpty)
    }

    func testUnannouncedFarRaceCanSetReminder() {
        // 比賽在 60 天之後：報名日仍可能公布，允許設「公布時通知」。
        XCTAssertTrue(ReminderPlanner.canSetReminder(for: race(end: "2027-02-10"), now: at("2026-12-10", 12)))
    }

    func testUnannouncedNearRaceCannotSetReminder() {
        // 比賽在 60 天內還沒有報名日：多半已在官網報完，不給設提醒。
        XCTAssertFalse(ReminderPlanner.canSetReminder(for: race(end: "2027-02-08"), now: at("2026-12-10", 12)))
    }

    func testUnannouncedIsEmpty() {
        let r = race()
        XCTAssertTrue(ReminderPlanner.plan(for: r, now: day("2026-12-06"), announcedAlreadySent: false).isEmpty)
    }

    func testClosedIsEmpty() {
        let r = race(signup: "2026-10-01", deadline: "2026-11-01")
        XCTAssertTrue(ReminderPlanner.plan(for: r, now: day("2026-12-06"), announcedAlreadySent: false).isEmpty)
    }

    func testOpeningDayBefore9KeepsOpensToday() {
        let now = at("2026-12-20", 8)
        let withDeadline = ReminderPlanner.plan(for: race(signup: "2026-12-20", deadline: "2027-01-31"), now: now, announcedAlreadySent: false)
        // 1.0.2 起截止提醒一起排
        XCTAssertEqual(withDeadline.map(\.id), ["runner.c1.opensToday", "runner.c1.closesIn3", "runner.c1.closesIn1"])
        XCTAssertEqual(withDeadline.map(\.fireDate), [at("2026-12-20", 9), at("2027-01-28", 9), at("2027-01-30", 9)])
        let noDeadline = ReminderPlanner.plan(for: race(signup: "2026-12-20"), now: now, announcedAlreadySent: false)
        XCTAssertEqual(noDeadline.map(\.id), ["runner.c1.opensToday"])
    }

    func testNinePMSameDayIsSkipped() {
        let r = race(signup: "2026-12-20", deadline: "2026-12-23")
        let plan = ReminderPlanner.plan(for: r, now: at("2026-12-20", 21), announcedAlreadySent: false)
        XCTAssertEqual(plan.map(\.id), ["runner.c1.closesIn1"])
    }

    func testExactlyNineIsSkipped() {
        let r = race(signup: "2026-12-20", deadline: "2027-01-31")
        let plan = ReminderPlanner.plan(for: r, now: at("2026-12-20", 9), announcedAlreadySent: false)
        XCTAssertEqual(plan.map(\.id), ["runner.c1.closesIn3", "runner.c1.closesIn1"])
    }

    func testIdsAreStable() {
        let r = race(signup: "2026-12-20", deadline: "2027-01-31")
        let now = at("2026-12-10", 8)
        XCTAssertEqual(ReminderPlanner.plan(for: r, now: now, announcedAlreadySent: false),
                       ReminderPlanner.plan(for: r, now: now, announcedAlreadySent: false))
    }

    func testAnnouncement() {
        let now = at("2026-12-06", 10)
        let a = ReminderPlanner.announcement(for: race(signup: "2026-12-20"), now: now)
        XCTAssertEqual(a.id, "runner.c1.announced")
        XCTAssertEqual(a.fireDate, now.addingTimeInterval(5))
        XCTAssertEqual(a.body, "報名日期已公布：12/20 開報")
    }
}

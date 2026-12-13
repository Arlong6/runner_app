import XCTest
@testable import RunnerApp

final class RaceDisplayTests: XCTestCase {
    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }

    /// 台北時間 `yyyy-MM-dd HH:mm`
    private func at(_ s: String, _ hour: Int, _ minute: Int = 0) -> Date {
        TaipeiCalendar.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(s))!
    }

    private func race(start: String = "2027-03-14", end: String? = nil,
                      signupStart: String? = nil, deadline: String? = nil,
                      status: String = "", distances: [String] = [],
                      place: String = "臺北市", venue: String? = nil, organizer: String? = nil,
                      officialURL: String? = nil) -> Race {
        let endDay = end.map(day) ?? TaipeiCalendar.calendar.date(byAdding: .day, value: 1, to: day(start))!
        return Race(id: "t", name: "t", start: day(start), end: endDay, place: place, venue: venue,
                    distances: distances, signupStart: signupStart.map(day), deadline: deadline.map(day),
                    status: status, organizer: organizer, url: URL(string: "https://running.biji.co/x")!,
                    officialURL: officialURL.flatMap { URL(string: $0) })
    }

    // MARK: - 報名狀態標籤

    func testBadgeNotYetOpen() {
        let b = SignupBadge(race: race(signupStart: "2026-12-20", deadline: "2027-01-31"), now: at("2026-12-10", 8))
        XCTAssertEqual(b, .opens(day("2026-12-20")))
        XCTAssertEqual(b.text, "12/20 開報")
    }

    func testBadgeOpenShowsDaysLeft() {
        let b = SignupBadge(race: race(signupStart: "2026-11-20", deadline: "2026-12-25"), now: at("2026-12-10", 8))
        XCTAssertEqual(b, .open(daysLeft: 15))
        XCTAssertEqual(b.text, "報名中，剩 15 天")
    }

    func testBadgeOpenWithoutDeadline() {
        let b = SignupBadge(race: race(signupStart: "2026-11-20"), now: at("2026-12-10", 8))
        XCTAssertEqual(b, .open(daysLeft: nil))
        XCTAssertEqual(b.text, "報名中")
    }

    func testBadgeClosingSoonOnceLastDeadlineReminderHasPassed() {
        let r = race(signupStart: "2026-11-01", deadline: "2026-12-11")
        // 截止前 1 天 09:00 之前：仍是一般報名中
        XCTAssertEqual(SignupBadge(race: r, now: at("2026-12-10", 8, 59)), .open(daysLeft: 1))
        // 截止前 1 天 09:00 起：即將截止
        XCTAssertEqual(SignupBadge(race: r, now: at("2026-12-10", 9)), .closingSoon)
        XCTAssertEqual(SignupBadge(race: r, now: at("2026-12-11", 20)), .closingSoon)
        XCTAssertEqual(SignupBadge.closingSoon.text, "即將截止")
    }

    func testBadgeUnannouncedAndClosed() {
        // 有官網連結才說「見官網」；沒有就照實說來源沒提供日期。
        XCTAssertEqual(SignupBadge(race: race(status: "報名時間未定", officialURL: "https://example.org/"), now: at("2026-12-10", 8)).text, "報名資訊見官網")
        XCTAssertEqual(SignupBadge(race: race(status: "報名時間未定"), now: at("2026-12-10", 8)).text, "未提供報名日期")
        XCTAssertEqual(SignupBadge(race: race(status: "已截止報名"), now: at("2026-12-10", 8)).text, "已截止")
    }

    // MARK: - 篩選

    func testDistanceFilterLabelsCoverAllGroupsInOrder() {
        XCTAssertEqual(DistanceGroup.ordered.map(\.label), ["10K 以下", "10K–半馬", "半馬", "全馬", "超馬"])
    }

    func testFilterByDistanceGroup() {
        let half = race(distances: ["25K"])
        var f = RaceFilter()
        XCTAssertTrue(f.matches(half))
        f.distance = .half
        XCTAssertTrue(f.matches(half))
        f.distance = .full
        XCTAssertFalse(f.matches(half))
    }

    func testFilterRegionTreatsTaiAndTaiVariantsAsOne() {
        XCTAssertEqual(race(place: "台北市").regionKey, "臺北市")
        XCTAssertEqual(race(place: "日本").regionKey, "海外")
        var f = RaceFilter()
        f.region = "臺北市"
        XCTAssertTrue(f.matches(race(place: "台北市")))
        XCTAssertFalse(f.matches(race(place: "新北市")))
    }

    func testRegionOptionsOrderedNorthToSouthWithOverseasLast() {
        let races = [race(place: "高雄市"), race(place: "日本"), race(place: "台北市"), race(place: "臺北市")]
        XCTAssertEqual(RaceFilter.regionOptions(for: races), ["臺北市", "高雄市", "海外"])
    }

    // MARK: - 文字格式

    func testStaleBannerUsesBundledLabelWhenNoUpdateTime() {
        XCTAssertEqual(RaceFormat.staleBanner(updatedAt: nil), "目前顯示內附資料（離線）")
        XCTAssertEqual(RaceFormat.staleBanner(updatedAt: at("2026-12-06", 14, 5)), "資料更新於 12/6 14:05（離線）")
    }

    func testDateLineShowsWeekdayAndTreatsEndAsExclusive() {
        XCTAssertEqual(RaceFormat.dateLine(race(start: "2027-03-14")), "2027/3/14（日）")
        XCTAssertEqual(RaceFormat.dateLine(race(start: "2027-03-13", end: "2027-03-15")), "2027/3/13（六） – 3/14（日）")
    }

    func testSignupRange() {
        XCTAssertEqual(RaceFormat.signupRange(race(signupStart: "2026-12-20", deadline: "2027-01-31")), "報名 12/20 – 1/31")
        XCTAssertEqual(RaceFormat.signupRange(race(signupStart: "2026-12-20")), "報名 12/20 起")
        XCTAssertEqual(RaceFormat.signupRange(race(deadline: "2027-01-31")), "報名至 1/31")
        XCTAssertNil(RaceFormat.signupRange(race()))
    }

    func testLocationAndOrganizerCleanup() {
        XCTAssertEqual(RaceFormat.location(race(place: "臺南市", venue: "  安平  ")), "臺南市・安平")
        XCTAssertEqual(RaceFormat.location(race(place: "臺南市")), "臺南市")
        XCTAssertEqual(RaceFormat.organizer(race(organizer: "光圈整合\n      、      東成醬油")), "光圈整合、東成醬油")
        XCTAssertEqual(RaceFormat.organizer(race(organizer: " Tokyo  Marathon\n Foundation ")), "Tokyo Marathon Foundation")
        XCTAssertNil(RaceFormat.organizer(race(organizer: "  ")))
    }
}

import XCTest
@testable import RunnerApp

/// 1.0.1：搜尋、回報資料錯誤、加入行事曆、已截止的鈴鐺。
final class ImprovementsTests: XCTestCase {
    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }

    private func race(name: String = "2027 田中馬拉松", start: String = "2027-03-14", end: String = "2027-03-15",
                      place: String = "彰化縣", venue: String? = "田中高中") -> Race {
        Race(id: "13999", name: name, start: day(start), end: day(end), place: place, venue: venue,
             url: URL(string: "https://running.biji.co/index.php?q=competition&act=info&cid=13999")!)
    }

    // MARK: - 搜尋

    func testEmptyQueryMatchesEverything() {
        let f = RaceFilter(query: "   ")
        XCTAssertTrue(f.matches(race()))
        XCTAssertFalse(f.isActive)
    }

    func testQueryMatchesNameSubstringIgnoringCaseAndTaiVariant() {
        XCTAssertTrue(RaceFilter(query: "田中").matches(race()))
        XCTAssertTrue(RaceFilter(query: "garmin").matches(race(name: "2027 Garmin Run 臺北站")))
        XCTAssertTrue(RaceFilter(query: "台北").matches(race(name: "2027 Garmin Run 臺北站")))
        XCTAssertFalse(RaceFilter(query: "高雄").matches(race()))
        XCTAssertTrue(RaceFilter(query: "田中").isActive)
    }

    func testQueryCombinesWithRegion() {
        XCTAssertFalse(RaceFilter(region: "臺北市", query: "田中").matches(race()))
        XCTAssertTrue(RaceFilter(region: "彰化縣", query: "田中").matches(race()))
    }

    // MARK: - 回報資料錯誤

    func testReportMailCarriesRaceNameIDAndSource() throws {
        let url = ReportLink.mailto(for: race())
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.scheme, "mailto")
        XCTAssertEqual(c.path, "arlongapp@gmail.com")
        let items = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], "跑賽提醒資料回報：2027 田中馬拉松")
        XCTAssertTrue(items["body"]?.contains("13999") == true)
        XCTAssertTrue(items["body"]?.contains("cid=13999") == true)
    }

    // MARK: - 加入行事曆

    func testCalendarDraftIsAllDayThroughLastRaceDay() {
        let d = CalendarDraft(race: race(start: "2027-03-14", end: "2027-03-16"))
        XCTAssertEqual(d.title, "2027 田中馬拉松")
        XCTAssertEqual(d.start, day("2027-03-14"))
        // 資料的 end 是隔天（不含）；全天行程的結束日要是最後一天。
        XCTAssertEqual(d.end, day("2027-03-15"))
        XCTAssertEqual(d.location, "彰化縣・田中高中")
        XCTAssertEqual(d.url, race().url)
    }

    func testCalendarDraftSingleDayEndsSameDay() {
        let d = CalendarDraft(race: race(start: "2027-03-14", end: "2027-03-15"))
        XCTAssertEqual(d.end, day("2027-03-14"))
    }

    // MARK: - 小工具

    func testWidgetPicksOpenRacesByNearestDeadline() {
        func r(_ id: String, start: String = "2027-03-01", signup: String?, deadline: String?, status: String = "") -> Race {
            Race(id: id, name: id, start: day(start), end: day(start), place: "臺北市",
                 signupStart: signup.map(day), deadline: deadline.map(day), status: status,
                 url: URL(string: "https://example.com/\(id)")!)
        }
        let now = day("2026-12-13")
        let races = [
            r("late", signup: "2026-11-01", deadline: "2027-01-20"),
            r("soon", signup: "2026-11-01", deadline: "2026-12-20"),
            r("closed", signup: "2026-10-01", deadline: "2026-12-01"),
            r("notYet", signup: "2027-01-05", deadline: "2027-02-01"),
            r("noDate", signup: nil, deadline: nil),
            r("mid", signup: "2026-11-01", deadline: "2027-01-05"),
            r("full", signup: "2026-11-01", deadline: "2026-12-25", status: "額滿"),
        ]
        XCTAssertEqual(ClosingSoon.pick(races, now: now, limit: 3).map(\.id), ["soon", "mid", "late"])
    }

    // MARK: - 鈴鐺

    func testBellSymbol() {
        XCTAssertEqual(RaceRow.bellSymbol(isOn: false, closed: false), "bell")
        XCTAssertEqual(RaceRow.bellSymbol(isOn: true, closed: false), "bell.fill")
        // 已截止、提醒已撤銷：不再用實心鈴鐺暗示「會通知」。
        XCTAssertEqual(RaceRow.bellSymbol(isOn: true, closed: true), "bell.slash")
    }
}

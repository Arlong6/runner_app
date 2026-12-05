import XCTest
@testable import RunnerApp

final class RaceTests: XCTestCase {
    private func loadRaces() throws -> [Race] {
        let url = try XCTUnwrap(Bundle(for: RaceTests.self).url(forResource: "races", withExtension: "json"))
        return try JSONDecoder().decode([Race].self, from: Data(contentsOf: url))
    }

    private func day(_ s: String) -> Date { TaipeiCalendar.parse(s)! }

    private func race(start: String = "2027-03-01", end: String = "2027-03-01",
                      signupStart: String? = nil, deadline: String? = nil,
                      status: String = "", distances: [String] = [],
                      place: String = "臺北市", url: String = "https://running.biji.co/x") -> Race {
        Race(id: "t", name: "t", start: day(start), end: day(end), place: place,
             distances: distances, signupStart: signupStart.map(day), deadline: deadline.map(day),
             status: status, url: URL(string: url)!)
    }

    func testDecodesAllFixtureRows() throws {
        let races = try loadRaces()
        XCTAssertEqual(races.count, 10)
        XCTAssertEqual(races.first?.id, "13073")
        XCTAssertEqual(races.first?.start, day("2026-11-29"))
        XCTAssertTrue(races.contains { $0.signupStart == nil })
        XCTAssertTrue(races.contains { $0.deadline == nil })
        XCTAssertTrue(races.contains { $0.id == "fuji2026" })
        XCTAssertTrue(races.contains { $0.regionGroup == "海外" })
    }

    func testDatesAreTaipeiMidnight() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let c = cal.dateComponents([.year, .month, .day, .hour], from: try loadRaces()[0].start)
        XCTAssertEqual([c.year, c.month, c.day, c.hour], [2026, 11, 29, 0])
    }

    func testPhaseNotYetOpen() {
        let r = race(signupStart: "2026-12-07", deadline: "2026-12-13", status: "12-13截止")
        XCTAssertEqual(signupPhase(of: r, today: day("2026-12-06")), .notYetOpen(opens: day("2026-12-07")))
    }

    func testPhaseOpenWithDeadlineStatusIsNotClosed() {
        let r = race(deadline: "2026-12-15", status: "12-15截止")
        XCTAssertEqual(signupPhase(of: r, today: day("2026-12-06")), .open(closes: day("2026-12-15")))
    }

    func testPhaseUnannounced() {
        let r = race(status: "報名時間未定")
        XCTAssertEqual(signupPhase(of: r, today: day("2026-12-06")), .unannounced)
    }

    func testPhaseClosedByStatusEvenIfDatesNotPassed() {
        let r = race(signupStart: "2026-11-01", deadline: "2027-01-01", status: "已截止報名")
        XCTAssertEqual(signupPhase(of: r, today: day("2026-12-06")), .closed)
    }

    func testPhaseClosedByDeadlineAndByEnd() {
        XCTAssertEqual(signupPhase(of: race(deadline: "2026-12-05"), today: day("2026-12-06")), .closed)
        XCTAssertEqual(signupPhase(of: race(start: "2026-12-01", end: "2026-12-02", deadline: "2026-12-10"),
                                   today: day("2026-12-06")), .closed)
    }

    func testDeadlineDayItselfIsStillOpen() {
        XCTAssertEqual(signupPhase(of: race(deadline: "2026-12-06"), today: day("2026-12-06")),
                       .open(closes: day("2026-12-06")))
    }

    func testSourceLabel() {
        XCTAssertEqual(race(url: "https://running.biji.co/index.php?q=competition").sourceLabel, "運動筆記")
        XCTAssertEqual(race(url: "https://mtfujimarathon.com/").sourceLabel, "主辦單位官網")
    }

    func testRegionGroup() {
        XCTAssertEqual(race(place: "屏東縣").regionGroup, "屏東縣")
        XCTAssertEqual(race(place: "日本・山梨富士河口湖").regionGroup, "海外")
        XCTAssertEqual(race(place: "美國").regionGroup, "海外")
    }

    func testDistanceGroups() {
        XCTAssertEqual(race(distances: ["42.195K", "21.0975K", "5K"]).distanceGroups, [.full, .half, .short])
        XCTAssertEqual(race(distances: ["50K", "10K"]).distanceGroups, [.ultra, .tenK])
        XCTAssertEqual(race(distances: ["48H"]).distanceGroups, [])
    }
}

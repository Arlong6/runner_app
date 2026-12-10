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

    private func decodeOne(officialURL: String?) throws -> Race {
        let field = officialURL.map { ",\"official_url\":\"\($0)\"" } ?? ",\"official_url\":null"
        let json = """
        [{"cid":"o","name":"o","start":"2027-03-01","end":"2027-03-02","place":"臺北市",
          "url":"https://running.biji.co/x"\(field)}]
        """
        return try XCTUnwrap(JSONDecoder().decode([Race].self, from: Data(json.utf8)).first)
    }

    func testDecodesOfficialURL() throws {
        XCTAssertEqual(try decodeOne(officialURL: "https://www.marathon.tokyo/").officialURL,
                       URL(string: "https://www.marathon.tokyo/"))
    }

    func testNullOrBadOfficialURLDecodesAsNil() throws {
        XCTAssertNil(try decodeOne(officialURL: nil).officialURL)
        XCTAssertNil(try decodeOne(officialURL: "").officialURL)
        XCTAssertNil(try decodeOne(officialURL: "not a url").officialURL)
    }

    func testInfoURLPrefersOfficialSite() throws {
        XCTAssertEqual(try decodeOne(officialURL: "https://www.marathon.tokyo/").infoURL,
                       URL(string: "https://www.marathon.tokyo/"))
        XCTAssertEqual(try decodeOne(officialURL: nil).infoURL, URL(string: "https://running.biji.co/x"))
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
            }

    func testDistanceGapsAreCovered() {
        XCTAssertEqual(race(distances: ["12K"]).distanceGroups, [.tenK])
        XCTAssertEqual(race(distances: ["11K"]).distanceGroups, [.tenK])
        XCTAssertEqual(race(distances: ["30K"]).distanceGroups, [.half])
        XCTAssertEqual(race(distances: ["21.1K"]).distanceGroups, [.half])
        XCTAssertEqual(race(distances: ["42K"]).distanceGroups, [.full])
        XCTAssertEqual(race(distances: ["48H"]).distanceGroups, [.ultra])
        XCTAssertEqual(race(distances: ["6H"]).distanceGroups, [.ultra])
        XCTAssertEqual(race(distances: ["43K"]).distanceGroups, [.ultra])
    }

    func testEveryRealDistanceStringMapsToAGroup() throws {
        // 取自 docs/races.json 的全部相異距離字串
        let real = [
        "0.15K", "1.8K", "10.5K", "10.6K", "10.7K", "100K", "109K", "10K", "11.5K", "11.7K", "113K",
        "115.1K", "11K", "12.2K", "12.3K", "12.5K", "120K", "12H", "12K", "13.14K", "13.2K", "13K", "14K",
        "160K", "16K", "170K", "19.75K", "2.5K", "20K", "21.0975K", "21.1K", "21.2K", "21.3K", "21.5K",
        "21.6K", "21K", "226K", "22K", "23.8K", "23K", "24.7K", "24H", "25K", "26.15K", "26K", "27.15K",
        "27.75K", "27K", "28K", "29.8K", "2K", "3.5K", "30K", "31.8K", "32.6K", "35K", "37.4K", "3K",
        "4.2K", "4.5K", "4.6K", "42.195K", "42.1K", "42.2K", "42K", "43K", "44K", "45K", "48.6K", "48H",
        "4H", "4K", "5.2K", "5.3K", "5.4K", "5.5K", "5.8K", "50.3K", "50K", "51.2K", "51.5K", "51.9K",
        "51K", "53.1K", "53K", "55K", "58.9K", "5K", "6.3K", "6.6K", "62K", "63K", "6H", "6K", "7.2K",
        "7.5K", "74K", "76K", "7K", "8.2K", "8.4K", "8.5K", "80K", "8K", "9.5K", "9.77K", "9.8K", "9K"
        ]
        for d in real {
            XCTAssertFalse(race(distances: [d]).distanceGroups.isEmpty, "\(d) has no group")
        }
        for r in try loadRaces() {
            for d in r.distances {
                XCTAssertFalse(race(distances: [d]).distanceGroups.isEmpty, "\(d) has no group")
            }
        }
    }
}

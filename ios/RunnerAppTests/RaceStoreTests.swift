import XCTest
@testable import RunnerApp

private struct StubLoader: RaceLoading {
    var result: Result<Data, Error>
    func load() async throws -> Data { try result.get() }
}

@MainActor
final class RaceStoreTests: XCTestCase {
    private var dir: URL!
    private var cacheURL: URL { dir.appendingPathComponent("races-cache.json") }

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func json(_ races: [(String, String, String)]) -> Data {
        let rows = races.map { id, start, end in
            """
            {"cid":"\(id)","name":"R\(id)","start":"\(start)","end":"\(end)","place":"臺北市",
             "distances":["10K"],"status":"","url":"https://example.com/\(id)"}
            """
        }
        return Data("[\(rows.joined(separator: ","))]".utf8)
    }

    private func date(_ s: String) -> Date { TaipeiCalendar.parse(s)! }

    func testSuccessWritesCache() async throws {
        let snapshot = json([("S", "2027-01-01", "2027-01-01")])
        let fresh = json([("A", "2027-02-01", "2027-02-01"), ("B", "2027-03-01", "2027-03-01")])
        let store = RaceStore(loader: StubLoader(result: .success(fresh)), cacheURL: cacheURL, snapshot: snapshot)
        XCTAssertEqual(store.races.map(\.id), ["S"])
        XCTAssertTrue(store.isStale)

        await store.refresh()
        XCTAssertEqual(Set(store.races.map(\.id)), ["A", "B"])
        XCTAssertFalse(store.isStale)
        XCTAssertNotNil(store.updatedAt)
        XCTAssertEqual(try Data(contentsOf: cacheURL), fresh)

        // 重啟後同步從快取載入
        let relaunched = RaceStore(loader: StubLoader(result: .failure(URLError(.notConnectedToInternet))),
                                   cacheURL: cacheURL, snapshot: snapshot)
        XCTAssertEqual(Set(relaunched.races.map(\.id)), ["A", "B"])
    }

    func testFallbackKeepsLastGoodData() async {
        let snapshot = json([("S", "2027-01-01", "2027-01-01")])
        let good = json([("A", "2027-02-01", "2027-02-01")])
        let store = RaceStore(loader: StubLoader(result: .success(good)), cacheURL: cacheURL, snapshot: snapshot)
        await store.refresh()
        XCTAssertFalse(store.isStale)

        let failing = RaceStore(loader: StubLoader(result: .failure(URLError(.timedOut))),
                                cacheURL: cacheURL, snapshot: snapshot)
        await failing.refresh()
        XCTAssertEqual(failing.races.map(\.id), ["A"])
        XCTAssertTrue(failing.isStale)

        // 同一個 store 先成功再失敗：races 不變
        final class Box: RaceLoading, @unchecked Sendable {
            var result: Result<Data, Error>
            init(_ r: Result<Data, Error>) { result = r }
            func load() async throws -> Data { try result.get() }
        }
        let box = Box(.success(good))
        let same = RaceStore(loader: box, cacheURL: dir.appendingPathComponent("other.json"), snapshot: snapshot)
        await same.refresh()
        box.result = .failure(URLError(.timedOut))
        await same.refresh()
        XCTAssertEqual(same.races.map(\.id), ["A"])
        XCTAssertTrue(same.isStale)
    }

    func testCancelledRefreshLeavesStateUntouched() async {
        let snapshot = json([("S", "2027-01-01", "2027-01-01")])
        let good = json([("A", "2027-02-01", "2027-02-01")])
        final class Box: RaceLoading, @unchecked Sendable {
            var result: Result<Data, Error>
            init(_ r: Result<Data, Error>) { result = r }
            func load() async throws -> Data { try result.get() }
        }
        let box = Box(.success(good))
        let store = RaceStore(loader: box, cacheURL: cacheURL, snapshot: snapshot)
        await store.refresh()
        XCTAssertFalse(store.isStale)
        for error in [CancellationError() as Error, URLError(.cancelled)] {
            box.result = .failure(error)
            await store.refresh()
            XCTAssertFalse(store.isStale)
            XCTAssertEqual(store.races.map(\.id), ["A"])
        }
    }

    func testCorruptJSONFallsBackToSnapshot() async throws {
        let snapshot = json([("S", "2027-01-01", "2027-01-01")])
        let store = RaceStore(loader: StubLoader(result: .success(Data("not json".utf8))),
                              cacheURL: cacheURL, snapshot: snapshot)
        await store.refresh()
        XCTAssertEqual(store.races.map(\.id), ["S"])
        XCTAssertTrue(store.isStale)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))

        // 快取檔本身壞掉也退回快照
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: cacheURL)
        let store2 = RaceStore(loader: StubLoader(result: .failure(URLError(.timedOut))),
                               cacheURL: cacheURL, snapshot: snapshot)
        XCTAssertEqual(store2.races.map(\.id), ["S"])
    }

    func testUpcomingSortedAndWindowed() async {
        let data = json([
            ("late", "2027-06-01", "2027-06-01"),
            ("past", "2026-11-01", "2026-11-02"),
            ("ongoing", "2026-12-05", "2026-12-07"),
            ("today", "2026-12-06", "2026-12-06"),
            ("soon", "2026-12-20", "2026-12-20"),
            ("edge", "2027-03-06", "2027-03-06"),
        ])
        let store = RaceStore(loader: StubLoader(result: .success(data)), cacheURL: cacheURL, snapshot: data)
        let today = date("2026-12-06")
        XCTAssertEqual(store.upcoming(today: today).map(\.id), ["ongoing", "today", "soon"])
        XCTAssertEqual(store.later(today: today).map(\.id), ["edge", "late"])
    }
}

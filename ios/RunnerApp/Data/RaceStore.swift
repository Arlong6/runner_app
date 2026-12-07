import Foundation

protocol RaceLoading {
    func load() async throws -> Data
}

struct RemoteRaceLoader: RaceLoading {
    static let url = URL(string: "https://runner-app-jet.vercel.app/races.json")!

    func load() async throws -> Data {
        var request = URLRequest(url: Self.url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

@MainActor
final class RaceStore: ObservableObject {
    @Published private(set) var races: [Race] = []
    @Published private(set) var updatedAt: Date?
    @Published private(set) var isStale: Bool = true

    private let loader: RaceLoading
    private let cacheURL: URL
    private let snapshot: Data
    private let defaults: UserDefaults
    private static let updatedAtKey = "races.updatedAt"

    /// 啟動時同步載入快取，沒有快取（或壞掉）就用內附快照，畫面立即有內容。
    init(loader: RaceLoading, cacheURL: URL, snapshot: Data, defaults: UserDefaults = .standard) {
        self.loader = loader
        self.cacheURL = cacheURL
        self.snapshot = snapshot
        self.defaults = defaults
        loadFromDisk()
    }

    func refresh() async {
        do {
            let data = try await loader.load()
            let decoded = try Self.decode(data)  // 先驗證能解碼才寫快取，壞資料不會蓋掉好快取
            try? FileManager.default.createDirectory(
                at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
            let now = Date()
            // 不讀檔案的修改時間（屬於 required-reason API），改記在 UserDefaults。
            defaults.set(now.timeIntervalSince1970, forKey: Self.updatedAtKey)
            races = decoded
            updatedAt = now
            isStale = false
        } catch {
            // 取消（例如背景任務到期）不是失敗：不動任何狀態。
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            // 失敗：保留目前已有的資料；只有在還沒有任何資料時才重新讀磁碟。
            if races.isEmpty { loadFromDisk() }
            isStale = true
        }
    }

    /// 進行中或未來的賽事（end ≥ 今天），start 在 `months` 個月內，依 start 排序。
    func upcoming(today: Date, months: Int = 3) -> [Race] {
        let (todayStart, cutoff) = window(today: today, months: months)
        return races.filter { $0.end >= todayStart && $0.start < cutoff }.sorted(by: Self.byStart)
    }

    /// `months` 個月之後才開跑的賽事。
    func later(today: Date, months: Int = 3) -> [Race] {
        let (todayStart, cutoff) = window(today: today, months: months)
        return races.filter { $0.end >= todayStart && $0.start >= cutoff }.sorted(by: Self.byStart)
    }

    // MARK: - Private

    private func window(today: Date, months: Int) -> (Date, Date) {
        let cal = TaipeiCalendar.calendar
        let todayStart = cal.startOfDay(for: today)
        return (todayStart, cal.date(byAdding: .month, value: months, to: todayStart) ?? todayStart)
    }

    private static func byStart(_ a: Race, _ b: Race) -> Bool {
        (a.start, a.id) < (b.start, b.id)
    }

    /// 逐筆容錯解碼：壞掉的列略過、其餘照用，免得一筆壞資料讓所有人永遠無法更新。
    /// 最外層不是陣列、或一筆都解不出來時才失敗（走 fallback）。
    private static func decode(_ data: Data) throws -> [Race] {
        let rows = try JSONDecoder().decode([LossyRace].self, from: data).compactMap(\.race)
        guard !rows.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "no decodable races"))
        }
        return rows
    }

    private struct LossyRace: Decodable {
        let race: Race?
        init(from decoder: Decoder) throws { race = try? Race(from: decoder) }
    }

    private func loadFromDisk() {
        if let data = try? Data(contentsOf: cacheURL), let decoded = try? Self.decode(data) {
            races = decoded
            updatedAt = (defaults.object(forKey: Self.updatedAtKey) as? Double).map(Date.init(timeIntervalSince1970:))
        } else if let decoded = try? Self.decode(snapshot) {
            races = decoded
            updatedAt = nil
        }
        isStale = true
    }
}

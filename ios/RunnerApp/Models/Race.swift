import Foundation

struct Race: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let start: Date
    let end: Date
    let place: String
    let venue: String?
    let distances: [String]
    let signupStart: Date?
    let deadline: Date?
    let status: String
    let organizer: String?
    let url: URL
    /// 詳情頁「官方網站」連結；沒有或格式不對就是 nil。
    let officialURL: URL?

    enum CodingKeys: String, CodingKey {
        case id = "cid"
        case name, start, end, place, venue, distances
        case signupStart = "signup_start"
        case deadline, status, organizer, url
        case officialURL = "official_url"
    }

    init(id: String, name: String, start: Date, end: Date, place: String, venue: String? = nil,
         distances: [String] = [], signupStart: Date? = nil, deadline: Date? = nil,
         status: String = "", organizer: String? = nil, url: URL, officialURL: URL? = nil) {
        self.id = id; self.name = name; self.start = start; self.end = end
        self.place = place; self.venue = venue; self.distances = distances
        self.signupStart = signupStart; self.deadline = deadline; self.status = status
        self.organizer = organizer; self.url = url; self.officialURL = officialURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func date(_ key: CodingKeys) throws -> Date {
            let s = try c.decode(String.self, forKey: key)
            guard let d = TaipeiCalendar.parse(s) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "bad date \(s)")
            }
            return d
        }
        func optDate(_ key: CodingKeys) throws -> Date? {
            guard let s = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
            guard let d = TaipeiCalendar.parse(s) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "bad date \(s)")
            }
            return d
        }
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        start = try date(.start)
        end = try date(.end)
        place = try c.decode(String.self, forKey: .place)
        venue = try c.decodeIfPresent(String.self, forKey: .venue)
        distances = try c.decodeIfPresent([String].self, forKey: .distances) ?? []
        signupStart = try optDate(.signupStart)
        deadline = try optDate(.deadline)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
        organizer = try c.decodeIfPresent(String.self, forKey: .organizer)
        url = try c.decode(URL.self, forKey: .url)
        // 壞連結不該讓整包解碼失敗：只收 http(s) 且有主機名稱的網址。
        officialURL = (try? c.decodeIfPresent(String.self, forKey: .officialURL))
            .flatMap { $0 }
            .flatMap { URL(string: $0) }
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") && !($0.host ?? "").isEmpty ? $0 : nil }
    }

    /// 查報名資訊用的網址：有官網用官網，否則用資料來源頁。
    var infoURL: URL { officialURL ?? url }

    var sourceLabel: String {
        (url.host ?? "").contains("biji.co") ? "運動筆記" : "主辦單位官網"
    }

    var regionGroup: String {
        Race.taiwanPlaces.contains(place) ? place : "海外"
    }

    /// 距離分組（窮盡，不讓賽事從篩選中消失）：
    /// short < 10K；tenK 10K–半馬（10 ..< 21）；half 半馬以上到全馬之前（21 ..< 41.895）；
    /// full 42.195 ± 0.3；ultra 超過全馬，時間制（"48H" 等）一律 ultra。無法解析的字串不分組。
    var distanceGroups: Set<DistanceGroup> {
        var groups = Set<DistanceGroup>()
        for d in distances {
            let unit = d.uppercased().last
            guard let km = Double(d.dropLast()) else { continue }
            if unit == "H" { groups.insert(.ultra); continue }
            guard unit == "K" else { continue }
            if abs(km - 42.195) < 0.3 { groups.insert(.full) }
            else if km > 42.195 { groups.insert(.ultra) }
            else if km >= 21 { groups.insert(.half) }
            else if km >= 10 { groups.insert(.tenK) }
            else { groups.insert(.short) }
        }
        return groups
    }

    static let taiwanPlaces: Set<String> = [
        "臺北市", "台北市", "新北市", "桃園市", "臺中市", "台中市", "臺南市", "台南市", "高雄市",
        "基隆市", "新竹市", "嘉義市", "新竹縣", "苗栗縣", "彰化縣", "南投縣", "雲林縣", "嘉義縣",
        "屏東縣", "宜蘭縣", "花蓮縣", "臺東縣", "台東縣", "澎湖縣", "金門縣", "連江縣",
    ]
}

extension Race {
    /// 比賽最後一天。資料的 end 是最後一天的隔天（不含，取自 Google 行事曆連結）；
    /// 手動賽事或舊資料 end == start 時就是 start。
    var lastDay: Date {
        let cal = TaipeiCalendar.calendar
        let prev = cal.date(byAdding: .day, value: -1, to: end) ?? end
        return max(start, prev)
    }

    /// 解碼整份 races.json，壞掉的列略過（App 與小工具共用）；一列都解不出來才丟錯。
    static func decodeList(_ data: Data) throws -> [Race] {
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
}

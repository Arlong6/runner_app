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

    enum CodingKeys: String, CodingKey {
        case id = "cid"
        case name, start, end, place, venue, distances
        case signupStart = "signup_start"
        case deadline, status, organizer, url
    }

    init(id: String, name: String, start: Date, end: Date, place: String, venue: String? = nil,
         distances: [String] = [], signupStart: Date? = nil, deadline: Date? = nil,
         status: String = "", organizer: String? = nil, url: URL) {
        self.id = id; self.name = name; self.start = start; self.end = end
        self.place = place; self.venue = venue; self.distances = distances
        self.signupStart = signupStart; self.deadline = deadline; self.status = status
        self.organizer = organizer; self.url = url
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
    }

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

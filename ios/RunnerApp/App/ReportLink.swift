import Foundation

/// 「回報資料錯誤」：開好寄件者、主旨與賽事資訊的 email。
enum ReportLink {
    static let address = "arlongapp@gmail.com"

    static func mailto(for race: Race) -> URL {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [
            URLQueryItem(name: "subject", value: "跑賽提醒資料回報：\(race.name)"),
            URLQueryItem(name: "body", value: """
                賽事：\(race.name)
                編號：\(race.id)
                資料來源：\(race.url.absoluteString)

                哪裡不對（例如報名日期、已額滿、已停辦）：

                """),
        ]
        // URLComponents 不會編碼「+」，郵件程式可能把它當空白；手動補上。
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }
}

import SwiftUI

struct AboutView: View {
    private static let email = "arlongapp@gmail.com"

    var body: some View {
        List {
            Section("資料來源") {
                Text("賽事資料整理自運動筆記（running.biji.co）與各主辦單位官網，只列出日期、地點、距離、報名期間等公開事實，每場都附原始連結。報名細節請以官方頁面為準。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("提醒") {
                Text("提醒只存在這支手機上，不會上傳。通知時間預設為台灣時間早上 9:00，可在「我的提醒」更改。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("聯絡") {
                Text("如為資料權利人並希望移除內容，請來信 \(Self.email)")
                    .fixedSize(horizontal: false, vertical: true)
                if let url = URL(string: "mailto:\(Self.email)") {
                    Link("寫信給我們", destination: url)
                }
            }
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Section {
                    LabeledContent("版本", value: version)
                }
            }
        }
        .navigationTitle("關於")
        .navigationBarTitleDisplayMode(.inline)
    }
}

import SwiftUI

/// 首次設提醒前的通知說明。審核經驗：只放一個按鈕。
struct PermissionPrimerView: View {
    /// 由呼叫端清掉 `primerRace` 來關閉本頁（這裡不呼叫 dismiss，以免先清掉要設提醒的賽事）。
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "bell.badge")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("開報、截止前提醒你")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("設了提醒的賽事，會在開放報名前 3 天、前 1 天與當天，截止前 3 天、前 1 天，以及比賽前一天通知你（預設早上 9:00，可在「我的提醒」更改）。\n\n接下來系統會詢問是否允許通知。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: onConfirm) {
                Text("好")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
    }
}

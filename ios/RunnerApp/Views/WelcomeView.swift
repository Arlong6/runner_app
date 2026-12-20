import SwiftUI

/// 第一次開啟的歡迎畫面：三頁說明，最後一頁「開始使用」。不需要帳號。
struct WelcomeView: View {
    let onDone: () -> Void
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let body: String
    }

    private let pages = [
        Page(symbol: "figure.run.circle.fill", title: "全台路跑賽事，一次看完",
             body: "每天自動整理運動筆記的賽事資料，依日期、地區、距離快速找到想跑的那一場。"),
        Page(symbol: "bell.badge.fill", title: "開報、截止前提醒你",
             body: "點一下鈴鐺，開放報名前、截止前與比賽前一天都會通知你，不再錯過熱門賽事。"),
        Page(symbol: "lock.shield.fill", title: "不用註冊，資料只在手機上",
             body: "不需要帳號，也不收集個人資料。提醒只存在這支手機，隨時可以取消。"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    pageView(pages[i]).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onDone()
                }
            } label: {
                Text(page < pages.count - 1 ? "下一步" : "開始使用")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)

            Button("略過", action: onDone)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .opacity(page < pages.count - 1 ? 1 : 0)
                .disabled(page == pages.count - 1)
                .padding(.bottom, 8)
        }
        .tint(Color.brand)
        .background(
            LinearGradient(colors: [Color.brand.opacity(0.18), Color(.systemBackground)],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }

    private func pageView(_ p: Page) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: p.symbol)
                .font(.system(size: 88))
                .foregroundStyle(Color.brand)
                .symbolRenderingMode(.hierarchical)
                .padding(.bottom, 8)
            Text(p.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(p.body)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
    }
}

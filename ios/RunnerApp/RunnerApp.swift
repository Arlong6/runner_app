import SwiftUI

@main
struct RunnerApp: App {
    @StateObject private var model = RunnerApp.makeModel()
    @StateObject private var welcome = WelcomeState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Color.brand)
                .environmentObject(welcome)
                .environmentObject(model)
                .environmentObject(model.raceStore)
                .environmentObject(model.reminderStore)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.onLaunchOrForeground() } }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTaskID)) {
            await model.handleBackgroundRefresh()
        }
    }

    @MainActor
    private static func makeModel() -> AppModel {
        #if DEBUG
        if UIFixture.current != nil { return UIFixture.makeModel() }
        #endif
        return AppModel.live()
    }
}

enum AppTab: Hashable {
    case races, reminders
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var welcome: WelcomeState
    @Environment(\.openURL) private var openURL
    @State private var tab: AppTab = .races
    @State private var showWelcome = false

    var body: some View {
        TabView(selection: $tab) {
            RaceListView()
                .tabItem { Label("賽事", systemImage: "figure.run") }
                .tag(AppTab.races)
            MyRemindersView()
                .tabItem { Label("我的提醒", systemImage: "bell") }
                .tag(AppTab.reminders)
        }
        .fullScreenCover(isPresented: $showWelcome) {
            WelcomeView {
                welcome.markSeen()
                showWelcome = false
            }
        }
        .onAppear { showWelcome = Self.welcomeWanted(welcome) }
        .sheet(item: $model.primerRace) { _ in
            PermissionPrimerView {
                Task { await model.confirmPrimer() }
            }
            .interactiveDismissDisabled()
        }
        .alert(item: $model.notice) { notice in
            switch notice {
            case .full:
                return Alert(title: Text("提醒已滿"),
                             message: Text("最多可設 \(ReminderStore.limit) 場。請先到「我的提醒」取消其他場次。"),
                             dismissButton: .default(Text("好")))
            case .denied:
                return Alert(title: Text("通知已關閉"),
                             message: Text("提醒已記下，但目前收不到通知。到設定開啟通知後就會照常提醒。"),
                             primaryButton: .default(Text("到設定開啟通知")) { openSettings(openURL) },
                             secondaryButton: .cancel(Text("稍後")))
            }
        }
        #if DEBUG
        .task { await applyFixture() }
        #endif
    }

    /// 正式版看 WelcomeState；UI 測試與截圖（有 fixture）只在加 -uiWelcome 時顯示。
    private static func welcomeWanted(_ welcome: WelcomeState) -> Bool {
        #if DEBUG
        if UIFixture.current != nil { return ProcessInfo.processInfo.arguments.contains("-uiWelcome") }
        #endif
        return welcome.shouldShow
    }

    #if DEBUG
    private func applyFixture() async {
        guard let fixture = UIFixture.current else { return }
        if fixture.tab == "reminders" || fixture.tab == "about" { tab = .reminders }
        if fixture.showPrimer { model.primerRace = model.raceStore.races.first { $0.id == "fx-notyet" } }
        if let id = fixture.autoRemindID, let race = model.raceStore.races.first(where: { $0.id == id }) {
            await model.tapReminder(race)
            // 等說明頁與系統詢問都處理完（權限已決定），再印出待發通知。
            while model.primerRace != nil || model.authorization == .notDetermined {
                try? await Task.sleep(for: .milliseconds(300))
            }
            try? await Task.sleep(for: .seconds(2))
            await UIFixture.logPending()
        }
    }
    #endif
}

/// 跳到本 App 的系統設定頁（只提供入口，不會再次觸發系統詢問）。
@MainActor
func openSettings(_ openURL: OpenURLAction) {
    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
}

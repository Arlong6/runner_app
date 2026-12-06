import SwiftUI

@main
struct RunnerApp: App {
    @StateObject private var model = AppModel.live()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Text("路跑行事曆")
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
}

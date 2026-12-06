import BackgroundTasks
import Foundation
import UserNotifications

enum ToggleResult: Equatable {
    case added, removed, full, closed
}

@MainActor
final class AppModel: ObservableObject {
    static let refreshTaskID = "com.arlongchien.RunnerApp.refresh"
    static let refreshInterval: TimeInterval = 6 * 3600

    let raceStore: RaceStore
    let reminderStore: ReminderStore
    private let scheduler: ReminderScheduler
    private let now: () -> Date
    private let submitRefreshRequest: (Date) -> Void
    private let requestAuthorization: () async -> Void

    init(raceStore: RaceStore, reminderStore: ReminderStore, scheduler: ReminderScheduler,
         now: @escaping () -> Date = Date.init,
         submitRefreshRequest: @escaping (Date) -> Void = AppModel.submitToSystem,
         requestAuthorization: @escaping () async -> Void = AppModel.requestSystemAuthorization) {
        self.requestAuthorization = requestAuthorization
        self.raceStore = raceStore
        self.reminderStore = reminderStore
        self.scheduler = scheduler
        self.now = now
        self.submitRefreshRequest = submitRefreshRequest
    }

    /// 正式組裝：內附快照 + Application Support 快取 + 系統通知中心。
    static func live() -> AppModel {
        let snapshot = Bundle.main.url(forResource: "races-snapshot", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) } ?? Data("[]".utf8)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let raceStore = RaceStore(loader: RemoteRaceLoader(),
                                  cacheURL: dir.appendingPathComponent("races-cache.json"),
                                  snapshot: snapshot)
        let reminderStore = ReminderStore()
        let scheduler = ReminderScheduler(center: SystemNotificationCenter(), store: reminderStore)
        return AppModel(raceStore: raceStore, reminderStore: reminderStore, scheduler: scheduler)
    }

    /// 啟動或回到前景：更新資料 → 重排提醒，並確保下一次背景更新已排入。
    func onLaunchOrForeground() async {
        scheduleNextRefresh()
        await raceStore.refresh()
        await scheduler.reschedule(races: raceStore.races, now: now())
    }

    func toggleReminder(_ race: Race) async -> ToggleResult {
        if reminderStore.contains(race.id) {
            reminderStore.remove(race.id)
            await scheduler.reschedule(races: raceStore.races, now: now())
            return .removed
        }
        if signupPhase(of: race, today: now()) == .closed { return .closed }
        guard reminderStore.add(race.id) else { return .full }
        // 授權要先問完再重排：scheduler 在未授權時不會排任何通知。已決定過時系統會直接回覆、不再彈窗。
        await requestAuthorization()
        await scheduler.reschedule(races: raceStore.races, now: now())
        return .added
    }

    func handleBackgroundRefresh() async {
        // 先排下一次，任務中途被系統中止也不會斷掉。
        scheduleNextRefresh()
        await raceStore.refresh()
        await scheduler.reschedule(races: raceStore.races, now: now())
    }

    private func scheduleNextRefresh() {
        submitRefreshRequest(now().addingTimeInterval(Self.refreshInterval))
    }

    nonisolated static func requestSystemAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    nonisolated static func submitToSystem(earliest: Date) {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = earliest
        try? BGTaskScheduler.shared.submit(request)
    }
}

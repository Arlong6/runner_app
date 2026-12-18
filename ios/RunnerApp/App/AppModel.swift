import BackgroundTasks
import Foundation
import UserNotifications

enum ToggleResult: Equatable {
    case added, removed, full, closed, tooLate
}

/// 設提醒後要給使用者的提示。
enum ReminderNotice: Identifiable, Equatable {
    case full, denied
    var id: Self { self }
}

@MainActor
final class AppModel: ObservableObject {
    nonisolated static let refreshTaskID = "com.arlongchien.RunnerApp.refresh"
    static let refreshInterval: TimeInterval = 6 * 3600

    let raceStore: RaceStore
    let reminderStore: ReminderStore
    private let scheduler: ReminderScheduler
    private let now: () -> Date
    private let submitRefreshRequest: (Date) -> Void
    private let requestAuthorization: () async -> Void
    private let readAuthorization: () async -> UNAuthorizationStatus

    /// 通知權限（啟動、回前景、設提醒後重讀）。
    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined
    /// 首次設提醒且權限未決定時，先顯示說明頁的賽事。
    @Published var primerRace: Race?
    @Published var notice: ReminderNotice?

    init(raceStore: RaceStore, reminderStore: ReminderStore, scheduler: ReminderScheduler,
         now: @escaping () -> Date = Date.init,
         submitRefreshRequest: @escaping (Date) -> Void = AppModel.submitToSystem,
         requestAuthorization: @escaping () async -> Void = AppModel.requestSystemAuthorization,
         authorizationStatus: @escaping () async -> UNAuthorizationStatus = AppModel.systemAuthorizationStatus) {
        self.requestAuthorization = requestAuthorization
        self.readAuthorization = authorizationStatus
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

    /// 畫面判斷報名狀態用的「現在」。
    var currentDate: Date { now() }

    /// 啟動或回到前景：更新資料 → 重排提醒，並確保下一次背景更新已排入。
    func onLaunchOrForeground() async {
        scheduleNextRefresh()
        await raceStore.refresh()
        reminderStore.rememberNames(from: raceStore.races)
        await scheduler.reschedule(races: raceStore.races, now: now())
        await refreshAuthorization()
    }

    /// 「我的提醒」改提醒時間：存起來並全部重排。
    func setReminderHour(_ hour: Int) async {
        guard hour != reminderStore.hour else { return }
        reminderStore.hour = hour
        await scheduler.reschedule(races: raceStore.races, now: now())
    }

    func refreshAuthorization() async {
        authorization = await readAuthorization()
    }

    /// 畫面上的鈴鐺／設提醒按鈕。權限未決定時先顯示說明頁（不直接跳系統詢問）；
    /// 權限被拒時照樣記下提醒，並提示到設定開啟（系統不會再次詢問）。
    func tapReminder(_ race: Race) async {
        if !reminderStore.contains(race.id) {
            await refreshAuthorization()
            if authorization == .notDetermined,
               ReminderPlanner.canSetReminder(for: race, now: now(), hour: reminderStore.hour) {
                primerRace = race
                return
            }
        }
        await applyToggle(race)
    }

    /// 說明頁按「好」：設提醒，並由系統詢問通知權限。
    func confirmPrimer() async {
        guard let race = primerRace else { return }
        primerRace = nil
        await applyToggle(race)
    }

    /// 以 cid 取消（「我的提醒」裡資料已移除的場次沒有 `Race` 可用）。
    func removeReminder(id: String) async {
        reminderStore.remove(id)
        await scheduler.reschedule(races: raceStore.races, now: now())
    }

    private func applyToggle(_ race: Race) async {
        let result = await toggleReminder(race)
        await refreshAuthorization()
        switch result {
        case .full: notice = .full
        case .added where authorization == .denied: notice = .denied
        default: break
        }
    }

    func toggleReminder(_ race: Race) async -> ToggleResult {
        if reminderStore.contains(race.id) {
            reminderStore.remove(race.id)
            await scheduler.reschedule(races: raceStore.races, now: now())
            return .removed
        }
        if signupPhase(of: race, today: now()) == .closed { return .closed }
        // 排不出任何提醒就不收，也不問權限（否則會顯示「已設提醒」卻永遠不響）。
        guard ReminderPlanner.canSetReminder(for: race, now: now(), hour: reminderStore.hour) else { return .tooLate }
        guard reminderStore.add(race.id, name: race.name) else { return .full }
        // 授權要先問完再重排：scheduler 在未授權時不會排任何通知。已決定過時系統會直接回覆、不再彈窗。
        await requestAuthorization()
        await scheduler.reschedule(races: raceStore.races, now: now())
        return .added
    }

    func handleBackgroundRefresh() async {
        // 先排下一次，任務中途被系統中止也不會斷掉。
        scheduleNextRefresh()
        await raceStore.refresh()
        reminderStore.rememberNames(from: raceStore.races)
        await scheduler.reschedule(races: raceStore.races, now: now())
    }

    private func scheduleNextRefresh() {
        submitRefreshRequest(now().addingTimeInterval(Self.refreshInterval))
    }

    nonisolated static func requestSystemAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    nonisolated static func systemAuthorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    nonisolated static func submitToSystem(earliest: Date) {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = earliest
        try? BGTaskScheduler.shared.submit(request)
    }
}

import Foundation
import UserNotifications

protocol NotificationCenterProtocol {
    func pendingIDs() async -> [String]
    func remove(ids: [String])
    func add(_ n: PlannedNotification) async throws
    func authorizationStatus() async -> UNAuthorizationStatus
}

/// 正式實作：包 `UNUserNotificationCenter`。
struct SystemNotificationCenter: NotificationCenterProtocol {
    private var center: UNUserNotificationCenter { .current() }

    func pendingIDs() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func remove(ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func add(_ n: PlannedNotification) async throws {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        content.userInfo = ["raceID": n.raceID]

        try await center.add(UNNotificationRequest(identifier: n.id, content: content, trigger: Self.trigger(for: n)))
    }

    static func trigger(for n: PlannedNotification) -> UNNotificationTrigger {
        if n.id.hasSuffix(".\(NotificationKind.announced.rawValue)") {
            // 「已公布」是立即通知（now + 5 秒），用倒數觸發。
            return UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, n.fireDate.timeIntervalSinceNow), repeats: false)
        }
        var comps = TaipeiCalendar.calendar.dateComponents(
            [.year, .month, .day, .hour, .minute], from: n.fireDate)
        // 沒帶曆法時系統會用裝置曆法解讀（民國/日本/佛曆下 2026 年會變成別的年份）。
        comps.calendar = TaipeiCalendar.calendar
        comps.timeZone = TaipeiCalendar.timeZone
        return UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }
}

/// 全部撤掉後依目前資料重排本 App 的提醒（id 前綴 `runner.`）。
///
/// 重排會讀待發清單、移除、再跨多個 await 加回；兩次交錯會留下舊資料的通知。
/// 因此同一時間只跑一輪，進行中再被呼叫時只保留最新一次的參數，跑完這輪後接著套用
/// （同 DayWord 的 PreferencesStore 作法）。呼叫端的 await 會等到它的參數被套用為止。
actor ReminderScheduler {
    static let idPrefix = "runner."
    /// iOS 每個 App 最多 64 則待發通知，留 4 格餘裕。
    static let maxPending = 60

    private let center: NotificationCenterProtocol
    private let store: ReminderStore
    private var running: Task<Void, Never>?
    private var pending: (races: [Race], now: Date)?

    init(center: NotificationCenterProtocol, store: ReminderStore) {
        self.center = center
        self.store = store
    }

    static func isOurs(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    func reschedule(races: [Race], now: Date) async {
        pending = (races, now)
        if let running {
            await running.value
            return
        }
        let task = Task {
            while let next = pending {
                pending = nil
                await perform(races: next.races, now: next.now)
            }
            // 與上面 while 判斷之間沒有 await，不會漏掉中途進來的參數。
            running = nil
        }
        running = task
        await task.value
    }

    private func perform(races: [Race], now: Date) async {
        let pendingOurs = await center.pendingIDs().filter(Self.isOurs)
        center.remove(ids: pendingOurs)

        // 授權每次重讀：使用者可能在設定裡關掉。
        let status = await center.authorizationStatus()
        guard status == .authorized || status == .provisional else {
            // 沒授權也要記下哪些場次「未公布」，之後開了通知、日期也公布時才發得出「已公布」。
            await MainActor.run {
                let byID = Dictionary(races.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let unannounced = store.raceIDs.filter { id in
                    byID[id].map { signupPhase(of: $0, today: now) == .unannounced } ?? false
                }
                store.wasUnannounced.formUnion(unannounced)
            }
            return
        }

        let announcedSuffix = ".\(NotificationKind.announced.rawValue)"
        // 剛排下、還沒送出的「已公布」（5 秒內又重排）要補回，否則會被上面的移除吃掉。
        let stillPendingAnnouncement = Set(pendingOurs.filter { $0.hasSuffix(announcedSuffix) })

        let (ids, wasUnannounced, announcedSent, hour) = await MainActor.run {
            (store.raceIDs, store.wasUnannounced, store.announcedSent, store.hour)
        }
        let byID = Dictionary(races.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var planned: [PlannedNotification] = []
        var newlyUnannounced: Set<String> = []
        for id in ids {
            guard let race = byID[id] else { continue }
            let phase = signupPhase(of: race, today: now)
            if phase == .unannounced { newlyUnannounced.insert(id) }

            let announcement = ReminderPlanner.announcement(for: race, now: now)
            let hasDates = race.signupStart != nil || race.deadline != nil
            let becameAnnounced = wasUnannounced.contains(id) && hasDates
                && phase != .unannounced && phase != .closed && !announcedSent.contains(id)
            if becameAnnounced || stillPendingAnnouncement.contains(announcement.id) {
                planned.append(announcement)
            }
            planned += ReminderPlanner.plan(for: race, now: now, announcedAlreadySent: announcedSent.contains(id),
                                            hour: hour)
            if let eve = ReminderPlanner.raceEve(for: race, now: now, hour: hour) { planned.append(eve) }
        }

        // 超過上限時保留最早觸發的（「已公布」是 now + 5 秒，一定留下）。
        planned.sort { $0.fireDate < $1.fireDate }
        var sent: Set<String> = []
        for n in planned.prefix(Self.maxPending) {
            do {
                try await center.add(n)
                if n.id.hasSuffix(announcedSuffix) { sent.insert(n.raceID) }
            } catch {
                continue
            }
        }

        await MainActor.run { [newlyUnannounced, sent] in
            store.wasUnannounced.formUnion(newlyUnannounced)
            store.announcedSent.formUnion(sent)
        }
    }
}

import Foundation

/// 第一次開啟 App 才顯示歡迎畫面；已設過提醒的舊使用者直接略過。
@MainActor
final class WelcomeState: ObservableObject {
    private static let seenKey = "welcome.seen"
    private let defaults: UserDefaults

    @Published private(set) var shouldShow: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let hasReminders = !(defaults.stringArray(forKey: "reminders.raceIDs") ?? []).isEmpty
        shouldShow = !defaults.bool(forKey: Self.seenKey) && !hasReminders
    }

    func markSeen() {
        defaults.set(true, forKey: Self.seenKey)
        shouldShow = false
    }
}

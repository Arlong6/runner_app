import SwiftUI

struct RaceRow: View {
    let race: Race
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var reminders: ReminderStore

    var body: some View {
        let badge = SignupBadge(race: race, now: model.currentDate, hour: model.reminderStore.hour)
        let isOn = reminders.contains(race.id)
        let canSet = ReminderPlanner.canSetReminder(for: race, now: model.currentDate, hour: reminders.hour)
        let finished = race.lastDay < TaipeiCalendar.calendar.startOfDay(for: model.currentDate)
        HStack(alignment: .top, spacing: 12) {
            DateTileView(tile: RaceFormat.dateTile(race), dimmed: badge == .closed)
            VStack(alignment: .leading, spacing: 6) {
                SignupBadgeView(badge: badge)
                Text(race.name)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !Self.showsBell(isOn: isOn, canSet: canSet) {
                // 排不出提醒（含已截止）：不放鈴鐺，詳情頁會說明。
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            } else {
                Button {
                    Task { await model.tapReminder(race) }
                } label: {
                    // 報名截止後仍有比賽前一天的提醒，比完才改成劃線鈴鐺。
                    Image(systemName: Self.bellSymbol(isOn: isOn, closed: finished))
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(isOn && !finished ? Color.brand : .secondary)
                .accessibilityLabel(isOn ? (finished ? "從我的提醒移除" : "取消提醒") : "設提醒")
                .accessibilityIdentifier("bell.\(race.id)")
            }
        }
        .padding(.vertical, 4)
    }

    /// 有設提醒，或現在設得出提醒，才顯示鈴鐺；已截止、來不及的一律不顯示。
    static func showsBell(isOn: Bool, canSet: Bool) -> Bool { isOn || canSet }

    /// 已沒有提醒可發（比完了）：改用劃線鈴鐺，不再用實心暗示「會通知」。
    static func bellSymbol(isOn: Bool, closed: Bool) -> String {
        guard isOn else { return "bell" }
        return closed ? "bell.slash" : "bell.fill"
    }

    private var summary: String {
        // 日期已在左側日期方塊，這裡只放地點與距離。
        [race.place, RaceFormat.distances(race, separator: " ")]
            .filter { !$0.isEmpty }
            .joined(separator: "  ")
    }
}

struct SignupBadgeView: View {
    let badge: SignupBadge

    var body: some View {
        Text(badge.text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var color: Color {
        switch badge {
        case .opens: return .blue
        case .open: return .green
        case .closingSoon: return .red
        case .unannounced, .closed: return .secondary
        }
    }
}

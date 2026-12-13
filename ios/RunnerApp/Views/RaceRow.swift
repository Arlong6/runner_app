import SwiftUI

struct RaceRow: View {
    let race: Race
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var reminders: ReminderStore

    var body: some View {
        let badge = SignupBadge(race: race, now: model.currentDate)
        let isOn = reminders.contains(race.id)
        let tooLate = !isOn && badge != .closed && !ReminderPlanner.canSetReminder(for: race, now: model.currentDate)
        HStack(alignment: .top, spacing: 12) {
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
            if tooLate {
                // 已排不出提醒：不放可點的鈴鐺，詳情頁會說明。
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            } else {
                Button {
                    Task { await model.tapReminder(race) }
                } label: {
                    Image(systemName: Self.bellSymbol(isOn: isOn, closed: badge == .closed))
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(isOn && badge != .closed ? .accentColor : .secondary)
                .disabled(badge == .closed && !isOn)
                .accessibilityLabel(isOn ? (badge == .closed ? "從我的提醒移除" : "取消提醒") : "設提醒")
                .accessibilityIdentifier("bell.\(race.id)")
            }
        }
        .padding(.vertical, 4)
    }

    /// 已截止的提醒已撤銷：改用劃線鈴鐺，不再用實心暗示「會通知」。
    static func bellSymbol(isOn: Bool, closed: Bool) -> String {
        guard isOn else { return "bell" }
        return closed ? "bell.slash" : "bell.fill"
    }

    private var summary: String {
        [RaceFormat.monthDay(race.start), race.place, RaceFormat.distances(race, separator: " ")]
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
        case .closingSoon: return .orange
        case .unannounced, .closed: return .secondary
        }
    }
}

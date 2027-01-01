import SwiftUI
import UserNotifications

struct MyRemindersView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RaceStore
    @EnvironmentObject private var reminders: ReminderStore
    @Environment(\.openURL) private var openURL
    @State private var showAbout = false

    var body: some View {
        let byID = Dictionary(store.races.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let groups = ReminderGroups.make(ids: reminders.raceIDs, races: store.races, now: model.currentDate)

        NavigationStack {
            List {
                Section {
                    Text("已設 \(reminders.raceIDs.count) / \(ReminderStore.limit) 場")
                        .font(.subheadline.weight(.semibold))
                    if model.authorization == .denied {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("通知已關閉，提醒不會送出", systemImage: "bell.slash")
                                .font(.subheadline)
                            Button("到設定開啟通知") { openSettings(openURL) }
                                .font(.subheadline.weight(.semibold))
                                .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                    }
                    Picker("提醒時間", selection: Binding(
                        get: { reminders.hour },
                        set: { hour in Task { await model.setReminderHour(hour) } }
                    )) {
                        ForEach(Self.hours, id: \.self) { Text(Self.hourLabel($0)).tag($0) }
                    }
                    .font(.subheadline)
                }

                if reminders.raceIDs.isEmpty {
                    Section {
                        Text("還沒有設提醒。到「賽事」頁點鈴鐺即可設定。")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    group(groups.active, byID: byID, title: nil,
                          footer: groups.awaitingRace.isEmpty && groups.ended.isEmpty ? "向左滑可取消提醒。" : nil)
                    group(groups.awaitingRace, byID: byID, title: "報名已截止，比賽前一天提醒",
                          footer: groups.ended.isEmpty ? "沒報到名的話，向左滑取消。" : nil)
                    group(groups.ended, byID: byID, title: "已結束",
                          footer: "向左滑可取消提醒。")
                }
            }
            .navigationTitle("我的提醒")
            .navigationDestination(for: String.self) { RaceDetailView(raceID: $0) }
            .navigationDestination(isPresented: $showAbout) { AboutView() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAbout = true } label: {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("關於")
                }
            }
        }
        #if DEBUG
        .onAppear { if UIFixture.current?.tab == "about" { showAbout = true } }
        #endif
    }

    /// 提醒時間選項：早上 6 點到晚上 10 點。
    static let hours = Array(6...22)

    static func hourLabel(_ hour: Int) -> String {
        let period = hour < 12 ? "早上" : hour < 18 ? "下午" : "晚上"
        let h12 = hour > 12 ? hour - 12 : hour
        return "\(period) \(h12):00"
    }

    @ViewBuilder
    private func group(_ ids: [String], byID: [String: Race], title: String?, footer: String?) -> some View {
        if !ids.isEmpty {
            Section {
                ForEach(ids, id: \.self) { id in
                    row(id: id, race: byID[id])
                        .swipeActions {
                            Button("取消提醒", role: .destructive) {
                                Task { await model.removeReminder(id: id) }
                            }
                        }
                }
            } header: {
                if let title { Text(title) }
            } footer: {
                if let footer { Text(footer) }
            }
        }
    }

    @ViewBuilder
    private func row(id: String, race: Race?) -> some View {
        if let race {
            let badge = SignupBadge(race: race, now: model.currentDate, hour: model.reminderStore.hour)
            let finished = race.lastDay < TaipeiCalendar.calendar.startOfDay(for: model.currentDate)
            NavigationLink(value: race.id) {
              HStack(alignment: .top, spacing: 12) {
                DateTileView(tile: RaceFormat.dateTile(race), dimmed: finished || badge == .closed)
                VStack(alignment: .leading, spacing: 6) {
                    if finished {
                        Text("已比完")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else if badge != .closed {
                        SignupBadgeView(badge: badge)
                    }
                    Text(race.name)
                        .font(.headline)
                        .foregroundStyle(finished ? Color.secondary : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(race.place)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
              }
              .padding(.vertical, 4)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("資料已移除")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(reminders.name(for: id) ?? "（名稱不明的賽事）")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("這場賽事已不在最新資料中，可向左滑取消。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
}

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
        // 有資料的依開跑日排序，資料已移除的放最後。
        let items = reminders.raceIDs.sorted { a, b in
            switch (byID[a], byID[b]) {
            case let (ra?, rb?): return (ra.start, ra.id) < (rb.start, rb.id)
            case (_?, nil): return true
            default: return false
            }
        }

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
                }

                if items.isEmpty {
                    Section {
                        Text("還沒有設提醒。到「賽事」頁點鈴鐺即可設定。")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(items, id: \.self) { id in
                            row(id: id, race: byID[id])
                                .swipeActions {
                                    Button("取消提醒", role: .destructive) {
                                        Task { await model.removeReminder(id: id) }
                                    }
                                }
                        }
                    } footer: {
                        Text("向左滑可取消提醒。")
                    }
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

    @ViewBuilder
    private func row(id: String, race: Race?) -> some View {
        if let race {
            let badge = SignupBadge(race: race, now: model.currentDate)
            NavigationLink(value: race.id) {
                VStack(alignment: .leading, spacing: 6) {
                    if badge == .closed {
                        Text("已截止（提醒已撤銷）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        SignupBadgeView(badge: badge)
                    }
                    Text(race.name)
                        .font(.headline)
                        .foregroundStyle(badge == .closed ? Color.secondary : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(RaceFormat.dateLine(race))  \(race.place)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("資料已移除")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("這場賽事已不在最新資料中，可向左滑取消。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
}

import SwiftUI

struct RaceListView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RaceStore
    @State private var filter = RaceFilter()
    @State private var showLater = false
    @State private var path = NavigationPath()

    var body: some View {
        let now = model.currentDate
        let upcoming = store.upcoming(today: now)
        let later = store.later(today: now)
        let shownUpcoming = upcoming.filter { filter.matches($0, now: now) }
        let shownLater = later.filter { filter.matches($0, now: now) }

        NavigationStack(path: $path) {
            List {
                Section {
                    if store.isStale {
                        Label(RaceFormat.staleBanner(updatedAt: store.updatedAt), systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    FilterBar(filter: $filter, regions: RaceFilter.regionOptions(for: upcoming + later))
                }
                .listRowSeparator(.hidden)

                Section("未來 3 個月") {
                    if shownUpcoming.isEmpty {
                        Text(filter.isActive ? "沒有符合條件的賽事"
                             : upcoming.isEmpty ? "未來 3 個月沒有賽事" : "未來 3 個月沒有可報名的賽事")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(shownUpcoming) { race in
                        NavigationLink(value: race.id) { RaceRow(race: race) }
                            .accessibilityIdentifier("race.\(race.id)")
                    }
                }

                if showLater {
                    Section("3 個月後") {
                        if shownLater.isEmpty {
                            Text("沒有符合條件的賽事").foregroundStyle(.secondary)
                        }
                        ForEach(shownLater) { race in
                            NavigationLink(value: race.id) { RaceRow(race: race) }
                            .accessibilityIdentifier("race.\(race.id)")
                        }
                    }
                } else if !shownLater.isEmpty {
                    Section {
                        Button("顯示 3 個月後的賽事（\(shownLater.count) 場）") { showLater = true }
                    }
                }
            }
            .navigationTitle("最近的賽事")
            .searchable(text: $filter.query, prompt: "搜尋賽事名稱")
            .navigationDestination(for: String.self) { RaceDetailView(raceID: $0) }
            .refreshable { await model.onLaunchOrForeground() }
        }
        #if DEBUG
        .onAppear(perform: applyFixture)
        #endif
    }

    #if DEBUG
    private func applyFixture() {
        guard let fixture = UIFixture.current else { return }
        filter = RaceFilter(region: fixture.region, distance: fixture.distance)
        if let id = fixture.detailID, path.isEmpty { path.append(id) }
    }
    #endif
}

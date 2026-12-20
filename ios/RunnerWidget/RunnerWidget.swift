import SwiftUI
import WidgetKit

/// 主畫面小工具：報名中、最快截止的幾場賽事。
/// 自己抓同一份 races.json；抓不到用內附資料。不讀 App 的提醒清單（那需要 App Group）。
struct ClosingSoonEntry: TimelineEntry {
    let date: Date
    let races: [Race]
}

struct ClosingSoonProvider: TimelineProvider {
    static let url = URL(string: "https://runner-app-jet.vercel.app/races.json")!

    func placeholder(in context: Context) -> ClosingSoonEntry {
        ClosingSoonEntry(date: .now, races: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (ClosingSoonEntry) -> Void) {
        Task { completion(ClosingSoonEntry(date: .now, races: await Self.load(now: .now))) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClosingSoonEntry>) -> Void) {
        Task {
            let now = Date.now
            let entry = ClosingSoonEntry(date: now, races: await Self.load(now: now))
            // 半天更新一次；截止日以天計，不需要更密。
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(12 * 3600))))
        }
    }

    static func load(now: Date) async -> [Race] {
        var data: Data?
        if let (d, resp) = try? await URLSession.shared.data(from: url),
           (resp as? HTTPURLResponse)?.statusCode == 200 { data = d }
        if data == nil, let snap = Bundle.main.url(forResource: "races-snapshot", withExtension: "json") {
            data = try? Data(contentsOf: snap)
        }
        guard let data, let races = try? JSONDecoder().decode([Race].self, from: data) else { return [] }
        return ClosingSoon.pick(races, now: now, limit: 3)
    }
}

struct ClosingSoonView: View {
    let entry: ClosingSoonEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("即將截止報名")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
            if entry.races.isEmpty {
                Spacer()
                Text("目前沒有報名中的賽事").font(.footnote).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.races.prefix(family == .systemSmall ? 2 : 3)) { race in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(race.name).font(.footnote.weight(.semibold)).lineLimit(1)
                        Text(line(race)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
    }

    private func line(_ race: Race) -> String {
        let deadline = race.deadline.map { "\(RaceFormat.monthDay($0)) 截止" } ?? ""
        return [deadline, race.place].filter { !$0.isEmpty }.joined(separator: "・")
    }
}

@main
struct RunnerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClosingSoon", provider: ClosingSoonProvider()) { entry in
            ClosingSoonView(entry: entry)
        }
        .configurationDisplayName("即將截止報名")
        .description("報名中、最快截止的賽事。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

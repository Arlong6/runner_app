import SwiftUI

struct RaceDetailView: View {
    let raceID: String
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RaceStore
    @EnvironmentObject private var reminders: ReminderStore
    @Environment(\.openURL) private var openURL
    @State private var calendarDraft: CalendarDraft?

    var body: some View {
        if let race = store.races.first(where: { $0.id == raceID }) {
            content(race)
        } else {
            ContentUnavailableView("資料已移除", systemImage: "questionmark.circle",
                                   description: Text("這場賽事已不在最新資料中。"))
        }
    }

    private func content(_ race: Race) -> some View {
        let badge = SignupBadge(race: race, now: model.currentDate, hour: model.reminderStore.hour)
        let isOn = reminders.contains(race.id)
        let urgent = badge == .closingSoon
        let tooLate = !isOn && badge != .closed
            && !ReminderPlanner.canSetReminder(for: race, now: model.currentDate, hour: reminders.hour)

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    DateTileView(tile: RaceFormat.dateTile(race), size: 72, dimmed: badge == .closed)
                    VStack(alignment: .leading, spacing: 8) {
                        SignupBadgeView(badge: badge)
                        Text(race.name)
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    fact("calendar", RaceFormat.dateLine(race))
                    fact("mappin.and.ellipse", RaceFormat.location(race))
                    if !race.distances.isEmpty {
                        fact("figure.run", RaceFormat.distances(race))
                    }
                    if let organizer = RaceFormat.organizer(race) {
                        fact("person.2", "主辦：\(organizer)")
                    }
                    if let range = RaceFormat.signupRange(race) {
                        fact("clock", range)
                    }
                }

                VStack(spacing: 10) {
                    if urgent { signupButton(race, prominent: true) }
                    reminderButton(race, isOn: isOn, closed: badge == .closed, tooLate: tooLate,
                                   prominent: !urgent && !tooLate)
                    if !urgent { signupButton(race, prominent: false) }
                }
                .padding(.top, 8)

                if tooLate, case .unannounced(let official) = badge {
                    note("資料來源沒有報名日期，比賽已近，報名可能已截止，請到\(official ? "官網" : "賽事頁")確認")
                } else if tooLate {
                    note("已無可排的提醒時間，請直接報名")
                }
                switch badge {
                case .unannounced(let official) where !tooLate:
                    note("資料來源還沒寫報名日期，也可能已經開放報名，請先到\(official ? "官網" : "賽事頁")查看。設提醒的話，公布後會通知你")
                case .open:
                    note("可能提前額滿，以報名頁為準")
                case .closingSoon:
                    note("即將截止，請盡早到報名頁完成報名")
                case .closed:
                    note(isOn ? "報名已截止。比賽前一天仍會提醒你；沒報到名的話可取消" : "報名已截止，無法設提醒")
                default:
                    EmptyView()
                }

                if race.end > model.currentDate {
                    Button {
                        calendarDraft = CalendarDraft(race: race)
                    } label: {
                        Label("比賽日加入行事曆", systemImage: "calendar.badge.plus")
                    }
                    .font(.subheadline)
                    .padding(.top, 4)
                }

                HStack {
                    Text("資料來源：\(race.sourceLabel)")
                    Spacer()
                    Button("回報資料錯誤") { openURL(ReportLink.mailto(for: race)) }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("賽事詳情")
        .sheet(item: $calendarDraft) { CalendarEditSheet(draft: $0).ignoresSafeArea() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 28)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func reminderButton(_ race: Race, isOn: Bool, closed: Bool, tooLate: Bool, prominent: Bool) -> some View {
        let title = tooLate ? "已來不及設提醒"
            : closed && isOn ? "從我的提醒移除" : isOn ? "已設提醒（點一下取消）" : "設提醒"
        let label = Label(title, systemImage: isOn ? "bell.fill" : "bell")
            .frame(maxWidth: .infinity)
        Group {
            if prominent && !isOn {
                Button { tap(race) } label: { label }.buttonStyle(.borderedProminent)
            } else {
                Button { tap(race) } label: { label }.buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .disabled((closed && !isOn) || tooLate)
    }

    private func tap(_ race: Race) {
        Task { await model.tapReminder(race) }
    }

    @ViewBuilder
    private func signupButton(_ race: Race, prominent: Bool) -> some View {
        // 報名日未公布：導去官網（沒有官網就是資料來源頁）自己確認，而不是假設還沒開報。
        let unannounced = signupPhase(of: race, today: model.currentDate) == .unannounced
        let target = unannounced ? race.infoURL : race.url
        let title = !unannounced ? "前往報名" : race.officialURL != nil ? "到官網看報名資訊" : "查看賽事頁"
        let label = Label(title, systemImage: "arrow.up.right.square")
            .frame(maxWidth: .infinity)
        Group {
            if prominent {
                Button { openURL(target) } label: { label }.buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button { openURL(target) } label: { label }.buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }
}

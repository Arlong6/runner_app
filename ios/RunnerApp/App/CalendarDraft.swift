import EventKit
import EventKitUI
import SwiftUI

/// 「加入行事曆」要帶的內容：全天行程，從比賽第一天到最後一天。
struct CalendarDraft: Equatable, Identifiable {
    var id: URL { url }
    let title: String
    let start: Date
    let end: Date
    let location: String
    let url: URL

    init(race: Race) {
        title = race.name
        start = race.start
        // 資料的 end 是隔天（不含）；全天行程的結束日要是最後一天。
        let lastDay = TaipeiCalendar.calendar.date(byAdding: .day, value: -1, to: race.end) ?? race.start
        end = max(lastDay, race.start)
        location = RaceFormat.location(race)
        url = race.url
    }
}

/// 系統的「新增行程」畫面。iOS 17 起用這個畫面加行程不需要行事曆權限。
struct CalendarEditSheet: UIViewControllerRepresentable {
    let draft: CalendarDraft
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.isAllDay = true
        event.startDate = draft.start
        event.endDate = draft.end
        event.timeZone = TaipeiCalendar.timeZone
        event.location = draft.location
        event.url = draft.url
        let vc = EKEventEditViewController()
        vc.eventStore = store
        vc.event = event
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func eventEditViewController(_ controller: EKEventEditViewController,
                                     didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}

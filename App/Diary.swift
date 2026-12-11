import EventKit
import SwiftUI

/// Reads the calendar chosen in Settings, to name a show after its event.
/// Read only: nothing here writes to a calendar.
@MainActor
final class Diary: ObservableObject {
    struct Choice: Identifiable, Hashable {
        let id: String
        let title: String
        let account: String
    }

    @Published private(set) var calendars: [Choice] = []
    @Published private(set) var allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    @Published private(set) var refused = EKEventStore.authorizationStatus(for: .event) == .denied

    /// The chosen calendar's id, empty for none. The title is kept as well:
    /// iOS may hand out new ids after a full sync.
    @AppStorage("calendar") var chosen = ""
    @AppStorage("calendarTitle") var chosenTitle = ""

    private var events = EKEventStore()

    /// Asks iOS for the calendars (once), then lists them.
    func open() async {
        if !allowed {
            allowed = (try? await events.requestFullAccessToEvents()) ?? false
            refused = !allowed
            // A store made before the answer may not see the calendars.
            if allowed { events = EKEventStore() }
        }
        list()
    }

    func list() {
        guard allowed else { calendars = []; return }
        calendars = events.calendars(for: .event)
            .map { Choice(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "") }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func choose(_ id: String) {
        chosen = id
        chosenTitle = calendars.first { $0.id == id }?.title ?? ""
    }

    /// The event of the chosen calendar that a recording started now belongs
    /// to. Nil with no calendar chosen, no access, or nothing near enough.
    func show(at now: Date = Date()) -> DiaryEvent? {
        guard allowed, !chosen.isEmpty else { return nil }
        let all = events.calendars(for: .event)
        guard let calendar = all.first(where: { $0.calendarIdentifier == chosen })
                ?? all.first(where: { !chosenTitle.isEmpty && $0.title == chosenTitle }) else { return nil }
        let window = events.predicateForEvents(withStart: now.addingTimeInterval(-86_400),
                                               end: now.addingTimeInterval(86_400), calendars: [calendar])
        let found = events.events(matching: window)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .map { DiaryEvent(title: $0.title ?? "", start: $0.startDate, end: $0.endDate) }
            // An event whose title is only emojis or brackets names nothing.
            .filter { !ShowName.clean($0.title).isEmpty }
        return ShowName.match(found, at: now)
    }
}

import CoreGraphics
import EventKit
import Foundation
import LoggerCore

/// The events behind the Next Up widget: every calendar on the phone except
/// the ones switched off in Setup, with repeating events expanded.
enum NextUpSource {
    private static let key = "nextUpFeed"
    private static let day: TimeInterval = 86_400

    static func calendars() -> [EKCalendar] {
        CalendarStore.shared.store.calendars(for: .event)
            .filter { $0.type != .birthday }
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    /// Events from two days ago to a week ahead, or the app's last saved copy if
    /// the calendar can't be read from here. Nil if there has never been access.
    static func events(now: Date = Date()) -> [FeedEvent]? {
        guard CalendarStore.shared.authorized else { return Shared.load(key) }
        let events = read(now)
        Shared.save(events, key)
        return events
    }

    private static func read(_ now: Date) -> [FeedEvent] {
        let hidden = Shared.nextUpHidden
        let shown = calendars().filter { !hidden.contains($0.calendarIdentifier) }
        guard !shown.isEmpty else { return [] }
        let store = CalendarStore.shared.store
        let predicate = store.predicateForEvents(
            withStart: now.addingTimeInterval(-2 * day), end: now.addingTimeInterval(7 * day), calendars: shown)
        return store.events(matching: predicate).compactMap { e in
            // Daily Logger's own events (sleep, places, Quick log) aren't appointments.
            if e.status == .canceled || e.notes?.contains(tagPrefix) == true { return nil }
            if e.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined { return nil }
            let title = e.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return FeedEvent(title: title.isEmpty ? "(No title)" : title,
                             begin: e.startDate.ms, end: e.endDate.ms, allDay: e.isAllDay, color: hex(e.calendar?.cgColor))
        }
    }

    private static func hex(_ color: CGColor?) -> UInt32? {
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = color?.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components, parts.count >= 3 else { return nil }
        return parts.prefix(3).reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}

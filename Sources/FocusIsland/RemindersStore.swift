import EventKit
import SwiftUI

struct TodoItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let notes: String?
    let due: Date?
    let dueHasTime: Bool
    let listTitle: String
    let listColor: Color
    let priority: Int
    let created: Date?

    var isOverdue: Bool {
        guard let due else { return false }
        return dueHasTime ? due < .now : due < Calendar.current.startOfDay(for: .now)
    }

    var isDueToday: Bool {
        due.map { Calendar.current.isDateInToday($0) } ?? false
    }

    init(_ reminder: EKReminder) {
        id = reminder.calendarItemIdentifier
        title = reminder.title ?? ""
        notes = reminder.notes
        let components = reminder.dueDateComponents
        due = components.flatMap { Calendar.current.date(from: $0) }
        dueHasTime = components?.hour != nil
        listTitle = reminder.calendar?.title ?? ""
        listColor = reminder.calendar.map { Color(cgColor: $0.cgColor) } ?? .gray
        priority = reminder.priority
        created = reminder.creationDate
    }

    /// Dated items first (earliest first), then by priority (1 = high, 0 = none), then oldest first.
    static func ordered(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        switch (lhs.due, rhs.due) {
        case let (l?, r?) where l != r: return l < r
        case (.some, nil): return true
        case (nil, .some): return false
        default: break
        }
        let lp = lhs.priority == 0 ? 10 : lhs.priority
        let rp = rhs.priority == 0 ? 10 : rhs.priority
        if lp != rp { return lp < rp }
        return (lhs.created ?? .distantPast) < (rhs.created ?? .distantPast)
    }
}

/// Apple Reminders via EventKit: incomplete reminders across all lists.
@MainActor
@Observable
final class RemindersStore {
    enum Access { case unknown, granted, denied }

    private(set) var items: [TodoItem] = []
    private(set) var access: Access = .unknown
    private(set) var lastError: String?

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var onChange: (() -> Void)?
    @ObservationIgnored private var observer: NSObjectProtocol?

    func start(onChange: @escaping () -> Void) async {
        self.onChange = onChange
        do {
            access = try await store.requestFullAccessToReminders() ? .granted : .denied
        } catch {
            access = .denied
            lastError = error.localizedDescription
        }
        guard access == .granted else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.reload() }
            }
        }
        await reload()
    }

    func reload() async {
        guard access == .granted else { return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let fetched: [TodoItem] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: (reminders ?? []).map(TodoItem.init))
            }
        }
        let sorted = fetched.filter { !$0.title.isEmpty }.sorted(by: TodoItem.ordered)
        if sorted != items { items = sorted }
        onChange?()
    }

    func complete(_ item: TodoItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
            items.removeAll { $0.id == item.id }
            onChange?()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func add(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, access == .granted else { return }
        guard let calendar = store.defaultCalendarForNewReminders() else {
            lastError = "没有默认的提醒事项列表"
            return
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = trimmed
        reminder.calendar = calendar
        do {
            try store.save(reminder, commit: true)
            lastError = nil
            Task { await reload() }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

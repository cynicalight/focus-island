import FocusIslandCore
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

struct ReminderList: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
}

/// Apple's smart lists. EventKit only exposes real lists, so these are rebuilt as filters
/// with the Reminders app's rules: Today = due today or overdue, Scheduled = has a due date.
enum ReminderScope: String, CaseIterable {
    case all
    case today
    case scheduled

    var title: String {
        switch self {
        case .all: "全部"
        case .today: "今天"
        case .scheduled: "已计划"
        }
    }

    func includes(_ item: TodoItem, now: Date = .now) -> Bool {
        switch self {
        case .all: return true
        case .scheduled: return item.due != nil
        case .today:
            guard let due = item.due else { return false }
            let calendar = Calendar.current
            let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
            return due < startOfTomorrow
        }
    }
}

/// Apple Reminders via EventKit: incomplete reminders in the chosen scope, from the lists not hidden in Settings.
@MainActor
@Observable
final class RemindersStore {
    enum Access { case unknown, granted, denied }

    private static let excludedKey = "excludedListIDs"
    private static let scopeKey = "reminderScope"
    private static let orderKey = "manualOrder"

    private(set) var items: [TodoItem] = []
    private(set) var lists: [ReminderList] = []
    private(set) var access: Access = .unknown
    private(set) var lastError: String?

    /// Drag-to-reorder result; IDs not in it fall back to `TodoItem.ordered` after the ordered ones.
    @ObservationIgnored private var manualOrder: [String] = UserDefaults.standard.stringArray(forKey: orderKey) ?? [] {
        didSet { UserDefaults.standard.set(manualOrder, forKey: Self.orderKey) }
    }

    /// Hidden lists are stored as exclusions so newly created lists show up by default.
    var excludedListIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: excludedKey) ?? []) {
        didSet {
            guard excludedListIDs != oldValue else { return }
            UserDefaults.standard.set(Array(excludedListIDs), forKey: Self.excludedKey)
            Task { await reload() }
        }
    }

    var scope: ReminderScope = UserDefaults.standard.string(forKey: scopeKey).flatMap(ReminderScope.init(rawValue:)) ?? .all {
        didSet {
            guard scope != oldValue else { return }
            UserDefaults.standard.set(scope.rawValue, forKey: Self.scopeKey)
            Task { await reload() }
        }
    }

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
        let calendars = store.calendars(for: .reminder)
        let allLists = calendars.map {
            ReminderList(id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor))
        }
        if allLists != lists { lists = allLists }
        let selected = calendars.filter { !excludedListIDs.contains($0.calendarIdentifier) }
        // An empty calendar array would mean "all lists" to EventKit.
        let fetched: [TodoItem]
        if selected.isEmpty {
            fetched = []
        } else {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: selected)
            fetched = await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    continuation.resume(returning: (reminders ?? []).map(TodoItem.init))
                }
            }
        }
        let now = Date.now
        let filtered = fetched.filter { !$0.title.isEmpty && scope.includes($0, now: now) }.sorted(by: TodoItem.ordered)
        let sorted = ManualOrder.apply(manualOrder, to: filtered, id: \.id)
        if sorted != items { items = sorted }
        onChange?()
    }

    func complete(_ item: TodoItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
            items.removeAll { $0.id == item.id }
            manualOrder.removeAll { $0 == item.id }
            onChange?()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Moves the visible item `id` to `destination` (index in `items` after the move) and saves the order.
    func move(_ id: String, to destination: Int) {
        guard let source = items.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(destination, 0), items.count - 1)
        guard source != target else { return }
        items.insert(items.remove(at: source), at: target)
        manualOrder = ManualOrder.merge(visible: items.map(\.id), into: manualOrder)
    }

    func add(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, access == .granted else { return }
        let visible = store.calendars(for: .reminder).filter { !excludedListIDs.contains($0.calendarIdentifier) }
        // Save into a list the island shows, or the new reminder would vanish right away.
        let defaultCalendar = store.defaultCalendarForNewReminders()
        guard let calendar = visible.first(where: { $0.calendarIdentifier == defaultCalendar?.calendarIdentifier })
            ?? visible.first(where: \.allowsContentModifications)
        else {
            lastError = "没有可添加的提醒事项列表"
            return
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = trimmed
        reminder.calendar = calendar
        // Like adding inside Reminders' Today / Scheduled lists: date it today (all-day) so it stays in scope.
        if scope != .all {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        }
        do {
            try store.save(reminder, commit: true)
            lastError = nil
            Task { await reload() }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

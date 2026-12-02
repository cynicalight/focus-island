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
    /// Real Reminders tags (from `ReminderTags`, not EventKit); empty when unreadable.
    var labels: [String] = []
    /// Real tags plus `#tags` written in the notes, which is how the island moves items between sections.
    var tags: [String] { labels + NoteTags.tags(in: notes) }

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

    /// Priority-first order for when the island drives Reminders' order: unset (0) goes last,
    /// ties fall back to the due-date/creation order.
    static func orderedByPriority(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        let lp = lhs.priority == 0 ? 10 : lhs.priority
        let rp = rhs.priority == 0 ? 10 : rhs.priority
        if lp != rp { return lp < rp }
        return ordered(lhs, rhs)
    }
}

struct TodoSection: Equatable {
    /// Section tag; nil for the single flat list.
    let title: String?
    let range: Range<Int>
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
    private static let syncOrderKey = "syncOrderToPriority"
    private static let sectionsKey = "sectionTags"

    /// Grouped by section when `sectionTags` is set: items of one section are contiguous, in section order.
    private(set) var items: [TodoItem] = []
    private(set) var lists: [ReminderList] = []
    private(set) var access: Access = .unknown
    private(set) var lastError: String?
    /// The Reminders stores couldn't be read, so every reminder counts as untagged.
    private(set) var tagsUnavailable = false

    /// Section tags in display order; empty = one flat list. Untagged reminders go to the last section.
    var sectionTags: [String] = UserDefaults.standard.stringArray(forKey: sectionsKey) ?? ["ongoing", "todo"] {
        didSet {
            guard sectionTags != oldValue else { return }
            UserDefaults.standard.set(sectionTags, forKey: Self.sectionsKey)
            Task { await reload() }
        }
    }

    /// Contiguous `items` ranges per section (empty ones included); one untitled section without sections.
    var sections: [TodoSection] {
        guard !sectionTags.isEmpty else { return [TodoSection(title: nil, range: items.indices)] }
        var result: [TodoSection] = []
        var start = 0
        for (index, tag) in sectionTags.enumerated() {
            var end = start
            while end < items.count, TagSections.section(for: items[end].tags, in: sectionTags) == index { end += 1 }
            result.append(TodoSection(title: tag, range: start..<end))
            start = end
        }
        return result
    }

    /// Writes the drag order into reminder priorities instead of a local-only list.
    var syncsOrderToPriority: Bool = UserDefaults.standard.object(forKey: syncOrderKey) as? Bool ?? true {
        didSet {
            guard syncsOrderToPriority != oldValue else { return }
            UserDefaults.standard.set(syncsOrderToPriority, forKey: Self.syncOrderKey)
            Task { await reload() }
        }
    }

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
        // Tags come from disk, off the main actor, while EventKit fetches.
        let tagsTask = sectionTags.isEmpty ? nil : Task.detached(priority: .userInitiated) { ReminderTags.load() }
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
        let tags = await tagsTask?.value
        let unavailable = tagsTask != nil && tags == nil
        if unavailable != tagsUnavailable { tagsUnavailable = unavailable }
        var filtered = fetched.filter { !$0.title.isEmpty && scope.includes($0, now: now) }
        if let tags {
            for index in filtered.indices { filtered[index].labels = tags[filtered[index].id] ?? [] }
        }
        // With the priorities carrying the order, the local list would fight them.
        let sorted = syncsOrderToPriority
            ? filtered.sorted(by: TodoItem.orderedByPriority)
            : ManualOrder.apply(manualOrder, to: filtered.sorted(by: TodoItem.ordered), id: \.id)
        let grouped = TagSections.group(sorted, sections: sectionTags, tags: \.tags).flatMap { $0 }
        if grouped != items { items = grouped }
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

    /// Saves an inline edit of the title and the notes body (the notes minus the section marker,
    /// which stays on the first line). A blank title, or text equal to the current one, is left alone.
    func edit(_ id: String, title: String, notesBody: String) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        let current = items[index]
        let newTitle = ReminderTitle.edited(title, original: current.title)
        let oldBody = NoteTags.composing(marker: nil, body: NoteTags.removing(sectionTags, from: current.notes))
        let bodyChanged = NoteTags.composing(marker: nil, body: notesBody) != oldBody
        guard newTitle != nil || bodyChanged else { return }
        if let newTitle { reminder.title = newTitle }
        if bodyChanged {
            let marker = NoteTags.sectionMarker(in: current.notes, sections: sectionTags)
            reminder.notes = NoteTags.composing(marker: marker, body: notesBody)
        }
        do {
            try store.save(reminder, commit: true)
            lastError = nil
            var edited = TodoItem(reminder)
            edited.labels = current.labels
            items[index] = edited
            onChange?()
        } catch {
            store.reset()
            lastError = error.localizedDescription
        }
    }

    /// Moves `id` to `position` among section `sectionIndex`'s items (counted after the move) and
    /// saves the order. Crossing sections rewrites the `#tag` marker in the reminder's notes,
    /// because EventKit can't write real tags.
    func move(_ id: String, toSection sectionIndex: Int, position: Int) {
        let sections = self.sections
        guard let source = items.firstIndex(where: { $0.id == id }),
              let from = sections.firstIndex(where: { $0.range.contains(source) }),
              sections.indices.contains(sectionIndex) else { return }
        let range = sections[sectionIndex].range
        let lower = range.lowerBound - (sectionIndex > from ? 1 : 0)
        let count = range.count - (sectionIndex == from ? 1 : 0)
        let target = lower + min(max(position, 0), count)
        guard sectionIndex != from || target != source else { return }

        var moved = items[source]
        var edited: EKReminder?
        if sectionIndex != from {
            // The last section collects everything unmatched, so it needs no marker.
            let tag = sectionIndex == sectionTags.count - 1 ? nil : sectionTags[sectionIndex]
            let notes = NoteTags.moving(moved.notes, to: tag, sections: sectionTags)
            guard TagSections.section(for: moved.labels + NoteTags.tags(in: notes), in: sectionTags) == sectionIndex else {
                lastError = "“\(moved.title)”在“提醒事项”里带有分区标签，要在那边去掉标签才能换分区"
                return
            }
            guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
            reminder.notes = notes
            edited = reminder
            let labels = moved.labels
            moved = TodoItem(reminder)
            moved.labels = labels
        }
        items.remove(at: source)
        items.insert(moved, at: target)
        persistMove(edited)
    }

    /// Saves the moved reminder's notes and the new order — every visible rank as its priority
    /// (1…9) when that sync is on, otherwise the local list — in one commit.
    private func persistMove(_ edited: EKReminder?) {
        do {
            var dirty = false
            // commit() only flushes saved objects; an edited-but-unsaved reminder is dropped.
            if let edited {
                try store.save(edited, commit: false)
                dirty = true
            }
            if syncsOrderToPriority {
                for (item, priority) in zip(items, OrderPriority.priorities(items.count)) {
                    // Reuse the edited instance so its unsaved-to-disk notes aren't overwritten.
                    let reminder = item.id == edited?.calendarItemIdentifier
                        ? edited : store.calendarItem(withIdentifier: item.id) as? EKReminder
                    guard let reminder, reminder.priority != priority else { continue }
                    reminder.priority = priority
                    try store.save(reminder, commit: false)
                    dirty = true
                }
                // The local list is no longer the source of truth once priorities carry the order.
                if dirty, !manualOrder.isEmpty { manualOrder = [] }
            } else {
                manualOrder = ManualOrder.merge(visible: items.map(\.id), into: manualOrder)
            }
            guard dirty else { return }
            try store.commit()
            lastError = nil
        } catch {
            store.reset()
            lastError = error.localizedDescription
        }
        Task { await reload() }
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

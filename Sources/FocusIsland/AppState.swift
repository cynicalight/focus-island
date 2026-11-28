import AppKit
import FocusIslandCore
import Observation

@MainActor
@Observable
final class AppState {
    private enum Keys {
        static let pinned = "pinnedReminderID"
        static let mode = "activityMode"
        static let shortcut = "shortcut"
    }

    var isExpanded = false
    var layout = IslandLayout.placeholder
    private(set) var activity = Activity.empty
    private(set) var matchedID: String?
    private(set) var accessibilityTrusted = false
    private(set) var screenCaptureGranted = false
    var shortcutRegistered = true

    var pinnedID: String? {
        didSet { UserDefaults.standard.set(pinnedID, forKey: Keys.pinned) }
    }

    var mode: ActivityMonitor.Mode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Keys.mode)
            monitor.mode = mode
            if mode == .ocr { Permissions.requestScreenCapture() }
        }
    }

    var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                UserDefaults.standard.set(data, forKey: Keys.shortcut)
            }
        }
    }

    let reminders = RemindersStore()
    @ObservationIgnored private var monitor: ActivityMonitor!

    init() {
        let defaults = UserDefaults.standard
        pinnedID = defaults.string(forKey: Keys.pinned)
        mode = defaults.string(forKey: Keys.mode).flatMap(ActivityMonitor.Mode.init(rawValue:)) ?? .window
        shortcut = defaults.data(forKey: Keys.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .default
        monitor = ActivityMonitor(mode: mode) { [weak self] activity in
            self?.update(activity: activity)
        }
    }

    func start() {
        accessibilityTrusted = Permissions.requestAccessibility()
        if mode == .ocr { Permissions.requestScreenCapture() }
        monitor.start()
        let reminders = reminders
        let onChange: () -> Void = { [weak self] in self?.rematch() }
        Task { await reminders.start(onChange: onChange) }
    }

    // MARK: Derived

    var pinnedItem: TodoItem? { pinnedID.flatMap { id in reminders.items.first { $0.id == id } } }
    var matchedItem: TodoItem? { matchedID.flatMap { id in reminders.items.first { $0.id == id } } }
    /// What the collapsed island calls "current task": an explicit pin wins over auto-matching.
    var focusItem: TodoItem? { pinnedItem ?? matchedItem }

    // MARK: Actions

    func togglePin(_ item: TodoItem) {
        pinnedID = pinnedID == item.id ? nil : item.id
    }

    func complete(_ item: TodoItem) {
        if pinnedID == item.id { pinnedID = nil }
        reminders.complete(item)
    }

    func add(title: String) {
        reminders.add(title: title)
    }

    // MARK: Activity

    private func update(activity new: Activity) {
        let trusted = Permissions.isAccessibilityTrusted
        if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
        let capture = Permissions.isScreenCaptureGranted
        if capture != screenCaptureGranted { screenCaptureGranted = capture }
        guard new != activity else { return }
        activity = new
        rematch()
    }

    private func rematch() {
        let candidates = reminders.items.map { ActivityMatcher.Candidate(id: $0.id, title: $0.title) }
        let id = ActivityMatcher.bestMatch(context: activity.matchingContext, candidates: candidates)
        if id != matchedID { matchedID = id }
    }
}

import AppKit
import FocusIslandCore
import Observation

enum ExpandTrigger: String, CaseIterable {
    case hover
    case click

    var title: String {
        switch self {
        case .hover: "悬停展开"
        case .click: "点击展开"
        }
    }
}

@MainActor
@Observable
final class AppState {
    private enum Keys {
        static let pinned = "pinnedReminderID"
        static let mode = "activityMode"
        static let shortcut = "shortcut"
        static let expandTrigger = "expandTrigger"
        static let displayID = "displayID"
        static let ocrInterval = "ocrInterval"
    }

    static let ocrIntervals: [TimeInterval] = [1, 2, 5, 10, 30]

    var isExpanded = false
    var layout = IslandLayout.placeholder
    private(set) var activity = Activity.empty
    private(set) var matchedID: String?
    private(set) var accessibilityTrusted = false
    private(set) var screenCaptureGranted = false
    private(set) var shortcutRegistered = true

    var pinnedID: String? {
        didSet { UserDefaults.standard.set(pinnedID, forKey: Keys.pinned) }
    }

    /// Reminder being edited inline; the panel's Esc handler checks it before collapsing.
    var editingID: String?
    var editingText = ""
    /// Notes draft without the section marker line, which the store keeps first.
    var editingNotes = ""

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
            registerShortcut()
        }
    }

    var expandTrigger: ExpandTrigger {
        didSet { UserDefaults.standard.set(expandTrigger.rawValue, forKey: Keys.expandTrigger) }
    }

    /// Display UUID the island lives on; nil = the primary display (the one with the menu bar).
    var displayID: String? {
        didSet {
            UserDefaults.standard.set(displayID, forKey: Keys.displayID)
            onDisplayChange?()
        }
    }

    var ocrInterval: TimeInterval {
        didSet {
            UserDefaults.standard.set(ocrInterval, forKey: Keys.ocrInterval)
            monitor.ocrInterval = ocrInterval
        }
    }

    let reminders = RemindersStore()
    @ObservationIgnored var onDisplayChange: (() -> Void)?
    /// Set by IslandController: typing into a row needs the panel to be key.
    @ObservationIgnored var onBeginEditing: () -> Void = {}
    /// Set by AppDelegate; the island's gear button calls it (the status item may be hidden by the notch).
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored private var monitor: ActivityMonitor!

    init() {
        let defaults = UserDefaults.standard
        pinnedID = defaults.string(forKey: Keys.pinned)
        mode = defaults.string(forKey: Keys.mode).flatMap(ActivityMonitor.Mode.init(rawValue:)) ?? .window
        shortcut = defaults.data(forKey: Keys.shortcut)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .default
        expandTrigger = defaults.string(forKey: Keys.expandTrigger).flatMap(ExpandTrigger.init(rawValue:)) ?? .hover
        displayID = defaults.string(forKey: Keys.displayID)
        ocrInterval = defaults.object(forKey: Keys.ocrInterval) as? Double ?? 1
        monitor = ActivityMonitor(mode: mode) { [weak self] activity in
            self?.update(activity: activity)
        }
        monitor.ocrInterval = ocrInterval
    }

    func start() {
        accessibilityTrusted = Permissions.requestAccessibility()
        if mode == .ocr { Permissions.requestScreenCapture() }
        registerShortcut()
        monitor.start()
        let reminders = reminders
        let onChange: () -> Void = { [weak self] in self?.rematch() }
        Task { await reminders.start(onChange: onChange) }
    }

    // MARK: Shortcut

    /// Releases the global hotkey so the recorder can receive the combination it currently owns.
    func pauseShortcut() {
        HotKey.shared.unregister()
    }

    func registerShortcut() {
        shortcutRegistered = HotKey.shared.register(shortcut)
    }

    // MARK: Derived

    var pinnedItem: TodoItem? { pinnedID.flatMap { id in reminders.items.first { $0.id == id } } }
    var matchedItem: TodoItem? { matchedID.flatMap { id in reminders.items.first { $0.id == id } } }
    /// What the collapsed island calls "current task": an explicit pin wins over auto-matching.
    var focusItem: TodoItem? { pinnedItem ?? matchedItem }

    // MARK: Actions

    /// Pinning makes the item the focus; its title goes to the clipboard so it can be pasted right away.
    func togglePin(_ item: TodoItem) {
        pinnedID = pinnedID == item.id ? nil : item.id
        guard pinnedID != nil else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.title, forType: .string)
    }

    func complete(_ item: TodoItem) {
        if pinnedID == item.id { pinnedID = nil }
        reminders.complete(item)
    }

    func add(title: String) {
        reminders.add(title: title)
    }

    // MARK: Inline edit

    func beginEditing(_ item: TodoItem) {
        guard editingID != item.id else { return }
        editingText = item.title
        editingNotes = NoteTags.removing(reminders.sectionTags, from: item.notes) ?? ""
        editingID = item.id
        onBeginEditing()
    }

    /// Saves the drafts; a blank or unchanged edit just ends the edit.
    func commitEditing() {
        guard let id = editingID else { return }
        editingID = nil
        reminders.edit(id, title: editingText, notesBody: editingNotes)
        editingText = ""
        editingNotes = ""
    }

    func cancelEditing() {
        guard editingID != nil else { return }
        editingID = nil
        editingText = ""
        editingNotes = ""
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
        // The edited reminder may have been completed or deleted elsewhere.
        if let editingID, !reminders.items.contains(where: { $0.id == editingID }) { cancelEditing() }
        let candidates = reminders.items.map { ActivityMatcher.Candidate(id: $0.id, title: $0.title) }
        let id = ActivityMatcher.bestMatch(context: activity.matchingContext, candidates: candidates)
        if id != matchedID { matchedID = id }
    }
}

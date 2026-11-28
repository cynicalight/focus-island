import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = AppState()
    private var island: IslandController!
    private var statusItem: NSStatusItem!
    private let recorder = ShortcutRecorder()

    func applicationDidFinishLaunching(_ notification: Notification) {
        island = IslandController(state: state)
        island.show()
        HotKey.shared.action = { [weak self] in self?.island.toggle() }
        registerShortcut()
        setupStatusItem()
        state.start()
    }

    private func registerShortcut() {
        state.shortcutRegistered = HotKey.shared.register(state.shortcut)
    }

    // MARK: Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "FocusIsland")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = NSMenuItem(
            title: state.isExpanded ? "收起" : "展开待办（\(state.shortcut.display)）",
            action: #selector(toggleIsland), keyEquivalent: ""
        )
        menu.addItem(toggle)
        menu.addItem(.separator())

        let modeHeader = NSMenuItem(title: "识别当前活动", action: nil, keyEquivalent: "")
        modeHeader.isEnabled = false
        menu.addItem(modeHeader)
        for mode in ActivityMonitor.Mode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.state = state.mode == mode ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "设置快捷键…（当前 \(state.shortcut.display)）", action: #selector(recordShortcut), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "刷新提醒事项", action: #selector(reloadReminders), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "打开“提醒事项”", action: #selector(openReminders), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 FocusIsland", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
    }

    @objc private func toggleIsland() { island.toggle() }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = ActivityMonitor.Mode(rawValue: raw) else { return }
        state.mode = mode
    }

    @objc private func recordShortcut() {
        HotKey.shared.unregister()
        recorder.begin { [weak self] shortcut in
            guard let self else { return }
            if let shortcut { self.state.shortcut = shortcut }
            self.registerShortcut()
        }
    }

    @objc private func reloadReminders() {
        Task { await state.reminders.reload() }
    }

    @objc private func openReminders() {
        Permissions.openRemindersApp()
    }
}

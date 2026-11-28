import AppKit
import SwiftUI

// KeyablePanel / IslandHostingView adapted from CodeIsland's PanelWindowController
// (https://github.com/wxtsky/CodeIsland), MIT License, Copyright (c) 2026 wxtsky.

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// The island overlaps the menu bar; AppKit would otherwise clamp it below on display changes.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// First click on a non-activating panel fires SwiftUI actions instead of only focusing it.
private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    var onMouseDown: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        window?.makeKey()
        super.mouseDown(with: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the borderless panel pinned to the top-center of the screen. The window is resized
/// to the collapsed bar when idle, so the transparent area never swallows menu-bar clicks.
@MainActor
final class IslandController {
    /// Short dwell before hover opens the island, so sweeping across the menu bar doesn't.
    private static let hoverOpenDelay: TimeInterval = 0.15
    private static let hoverCloseDelay: TimeInterval = 0.35

    private let state: AppState
    private var panel: KeyablePanel!
    private var shrinkWork: DispatchWorkItem?
    private var hoverWork: DispatchWorkItem?
    /// Hover-opened islands close when the pointer leaves; any click inside makes them stay.
    private var openedByHover = false
    private var monitors: [Any] = []

    init(state: AppState) {
        self.state = state
    }

    func show() {
        let panel = KeyablePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = IslandHostingView(rootView: IslandView(
            state: state,
            onToggle: { [weak self] in self?.toggle() },
            onHover: { [weak self] in self?.hoverChanged($0) }
        ))
        host.sizingOptions = []
        host.onMouseDown = { [weak self] in self?.openedByHover = false }
        panel.contentView = host
        self.panel = panel

        refreshScreen()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshScreen() }
        }
        state.onDisplayChange = { [weak self] in self?.refreshScreen() }
        installMonitors()
    }

    func toggle() {
        state.isExpanded ? collapse() : expand(byHover: false)
    }

    private func expand(byHover: Bool) {
        shrinkWork?.cancel()
        hoverWork?.cancel()
        openedByHover = byHover
        setFrame(expanded: true)
        // Hover must not take key focus from the app the user is typing in.
        if byHover {
            panel.orderFrontRegardless()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
        withAnimation(IslandAnimation.open) { state.isExpanded = true }
        Task { await state.reminders.reload() }
    }

    func collapse() {
        hoverWork?.cancel()
        guard state.isExpanded else { return }
        openedByHover = false
        withAnimation(IslandAnimation.close) { state.isExpanded = false }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.state.isExpanded else { return }
            self.setFrame(expanded: false)
        }
        shrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + IslandAnimation.closeSettle, execute: work)
    }

    private func hoverChanged(_ inside: Bool) {
        hoverWork?.cancel()
        hoverWork = nil
        let action: () -> Void
        let delay: TimeInterval
        if inside {
            guard state.expandTrigger == .hover, !state.isExpanded else { return }
            action = { [weak self] in self?.expand(byHover: true) }
            delay = Self.hoverOpenDelay
        } else {
            guard state.isExpanded, openedByHover else { return }
            action = { [weak self] in self?.collapse() }
            delay = Self.hoverCloseDelay
        }
        let work = DispatchWorkItem(block: action)
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func refreshScreen() {
        guard let screen = Displays.screen(for: state.displayID) else { return }
        state.layout = IslandLayout(screen: screen)
        setFrame(expanded: state.isExpanded)
    }

    private func setFrame(expanded: Bool) {
        guard let screen = Displays.screen(for: state.displayID) else { return }
        let layout = state.layout
        let width = (expanded ? layout.expandedWidth : layout.collapsedWidth) + 2 * IslandLayout.shoulder
        let height = expanded ? IslandLayout.expandedMaxHeight : layout.barHeight
        let frame = NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: true)
    }

    private func installMonitors() {
        // Click anywhere outside the island collapses it.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: {
            [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.isExpanded, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.collapse()
            }
        }) {
            monitors.append(global)
        }
        // Esc collapses while the panel is key.
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.keyCode == 53, self.state.isExpanded, event.window === self.panel else { return event }
            self.collapse()
            return nil
        }) {
            monitors.append(local)
        }
    }
}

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
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        super.mouseDown(with: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the borderless panel pinned to the top-center of the screen. The window is resized
/// to the collapsed bar when idle, so the transparent area never swallows menu-bar clicks.
@MainActor
final class IslandController {
    private let state: AppState
    private var panel: KeyablePanel!
    private var shrinkWork: DispatchWorkItem?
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
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = IslandHostingView(rootView: IslandView(state: state, onToggle: { [weak self] in self?.toggle() }))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel

        refreshScreen()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshScreen() }
        }
        installMonitors()
    }

    func toggle() {
        state.isExpanded ? collapse() : expand()
    }

    func expand() {
        shrinkWork?.cancel()
        setFrame(expanded: true)
        panel.makeKeyAndOrderFront(nil)
        withAnimation(IslandAnimation.open) { state.isExpanded = true }
        Task { await state.reminders.reload() }
    }

    func collapse() {
        guard state.isExpanded else { return }
        withAnimation(IslandAnimation.close) { state.isExpanded = false }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.state.isExpanded else { return }
            self.setFrame(expanded: false)
        }
        shrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + IslandAnimation.closeSettle, execute: work)
    }

    private func refreshScreen() {
        guard let screen = IslandLayout.preferredScreen else { return }
        state.layout = IslandLayout(screen: screen)
        setFrame(expanded: state.isExpanded)
    }

    private func setFrame(expanded: Bool) {
        guard let screen = IslandLayout.preferredScreen else { return }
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

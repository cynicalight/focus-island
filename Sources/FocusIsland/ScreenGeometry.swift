import AppKit

/// Island geometry for one screen. Notch detection follows CodeIsland's ScreenDetector.
struct IslandLayout: Equatable {
    var hasNotch: Bool
    var barHeight: CGFloat
    var notchWidth: CGFloat

    static let wingWidth: CGFloat = 136
    static let flatBarWidth: CGFloat = 380
    static let expandedContentWidth: CGFloat = 440
    static let expandedMaxHeight: CGFloat = 580
    /// Room on each side for NotchPanelShape's top "wings", which draw outside its rect.
    static let shoulder: CGFloat = 16

    static let placeholder = IslandLayout(hasNotch: false, barHeight: 24, notchWidth: 0)

    var collapsedWidth: CGFloat { hasNotch ? notchWidth + 2 * Self.wingWidth : Self.flatBarWidth }
    var expandedWidth: CGFloat { max(Self.expandedContentWidth, collapsedWidth) }

    init(hasNotch: Bool, barHeight: CGFloat, notchWidth: CGFloat) {
        self.hasNotch = hasNotch
        self.barHeight = barHeight
        self.notchWidth = notchWidth
    }

    init(screen: NSScreen) {
        let left = screen.auxiliaryTopLeftArea?.width ?? 0
        let right = screen.auxiliaryTopRightArea?.width ?? 0
        hasNotch = left > 0 || right > 0
        notchWidth = hasNotch ? screen.frame.width - left - right : 0
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        if screen.safeAreaInsets.top > 0 {
            barHeight = screen.safeAreaInsets.top
        } else {
            barHeight = menuBar > 5 ? menuBar : 24
        }
    }

    /// Primary display (the one with the menu bar).
    static var preferredScreen: NSScreen? { NSScreen.screens.first ?? NSScreen.main }
}

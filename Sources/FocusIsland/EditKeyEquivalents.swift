import AppKit

/// The app is an `.accessory` agent with no main menu, so there is no Edit menu to turn
/// ⌘A/⌘C/⌘V/⌘X/⌘Z into responder actions. Windows with text fields route them here instead.
enum EditKeyEquivalents {
    static func perform(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector
        switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "a"): action = #selector(NSResponder.selectAll(_:))
        case (.command, "c"): action = #selector(NSText.copy(_:))
        case (.command, "v"): action = #selector(NSText.paste(_:))
        case (.command, "x"): action = #selector(NSText.cut(_:))
        case (.command, "z"): action = Selector(("undo:"))
        case ([.command, .shift], "z"): action = Selector(("redo:"))
        default: return false
        }
        return NSApp.sendAction(action, to: nil, from: nil)
    }
}

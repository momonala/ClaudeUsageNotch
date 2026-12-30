import AppKit

/// A borderless panel returns `canBecomeKey == false`, which blocks text-field
/// editing. With `becomesKeyOnlyIfNeeded` and `.nonactivatingPanel`, overriding it
/// makes the panel key on click-into-field only, never foregrounding the app.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// An accessory app has no menu bar, so Edit-menu key equivalents never reach
    /// the focused field editor. Dispatch them down the responder chain.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        let action: Selector?
        switch event.charactersIgnoringModifiers {
        case "a": action = #selector(NSText.selectAll(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "x": action = #selector(NSText.cut(_:))
        case "z": action = Selector(("undo:"))
        default:  action = nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

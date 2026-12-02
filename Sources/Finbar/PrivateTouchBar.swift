import AppKit

/// Thin wrapper around the private Touch Bar APIs that let a background app own
/// the app region of the Touch Bar and put a button in the Control Strip.
///
/// These are undocumented and may change in any macOS update, so everything is
/// looked up at runtime and missing pieces are reported instead of crashing.
///
/// - `+[NSTouchBar presentSystemModalTouchBar:placement:systemTrayItemIdentifier:]`
///   shows a touch bar over every app. Placement 0 keeps the Control Strip, 1 uses the full width.
///   Passing a tray identifier ties the bar to the Control Strip button and, on recent
///   macOS versions, hides the Control Strip — so it is passed only in full-width mode.
/// - `+[NSTouchBar minimizeSystemModalTouchBar:]` / `dismissSystemModalTouchBar:` hide it again.
/// - `+[NSTouchBarItem addSystemTrayItem:]` / `removeSystemTrayItem:` register the Control Strip button.
/// - `DFRElementSetControlStripPresenceForIdentifier` (DFRFoundation) shows or hides that button.
/// - `DFRSystemModalShowsCloseBoxWhenFrontMost` (DFRFoundation) toggles the "x" close box.
enum PrivateTouchBar {
    private static let dfrFoundation: UnsafeMutableRawPointer? =
        dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    private static let presentSelector = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private static let minimizeSelector = NSSelectorFromString("minimizeSystemModalTouchBar:")
    private static let dismissSelector = NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let addTraySelector = NSSelectorFromString("addSystemTrayItem:")
    private static let removeTraySelector = NSSelectorFromString("removeSystemTrayItem:")

    /// What is missing on this system, if anything.
    static var missingPieces: [String] {
        var missing: [String] = []
        if class_getClassMethod(NSTouchBar.self, presentSelector) == nil { missing.append("NSTouchBar.presentSystemModalTouchBar") }
        if class_getClassMethod(NSTouchBarItem.self, addTraySelector) == nil { missing.append("NSTouchBarItem.addSystemTrayItem") }
        if symbol("DFRElementSetControlStripPresenceForIdentifier") == nil { missing.append("DFRElementSetControlStripPresenceForIdentifier") }
        return missing
    }

    static func present(_ touchBar: NSTouchBar, keepControlStrip: Bool, trayIdentifier: NSTouchBarItem.Identifier) {
        guard let method = class_getClassMethod(NSTouchBar.self, presentSelector) else { return }
        typealias Present = @convention(c) (AnyObject, Selector, AnyObject, Int64, AnyObject?) -> Void
        let present = unsafeBitCast(method_getImplementation(method), to: Present.self)
        // Tested on macOS 26: binding the bar to the tray item hides the Control Strip
        // whatever the placement, so the bar is bound only in full-width mode.
        let tray: AnyObject? = keepControlStrip ? nil : trayIdentifier.rawValue as NSString
        present(NSTouchBar.self, presentSelector, touchBar, keepControlStrip ? 0 : 1, tray)
    }

    static func minimize(_ touchBar: NSTouchBar) {
        callClassMethod(NSTouchBar.self, minimizeSelector, touchBar)
    }

    static func dismiss(_ touchBar: NSTouchBar) {
        callClassMethod(NSTouchBar.self, dismissSelector, touchBar)
    }

    static func addTrayItem(_ item: NSTouchBarItem) {
        callClassMethod(NSTouchBarItem.self, addTraySelector, item)
    }

    static func removeTrayItem(_ item: NSTouchBarItem) {
        callClassMethod(NSTouchBarItem.self, removeTraySelector, item)
    }

    static func setControlStripPresence(_ identifier: NSTouchBarItem.Identifier, _ present: Bool) {
        guard let pointer = symbol("DFRElementSetControlStripPresenceForIdentifier") else { return }
        typealias SetPresence = @convention(c) (CFString, ObjCBool) -> Void
        unsafeBitCast(pointer, to: SetPresence.self)(identifier.rawValue as CFString, ObjCBool(present))
    }

    static func showCloseBoxWhenFrontMost(_ show: Bool) {
        guard let pointer = symbol("DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        typealias ShowCloseBox = @convention(c) (ObjCBool) -> Void
        unsafeBitCast(pointer, to: ShowCloseBox.self)(ObjCBool(show))
    }

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        guard let dfrFoundation else { return nil }
        return dlsym(dfrFoundation, name)
    }

    private static func callClassMethod(_ cls: AnyClass, _ selector: Selector, _ argument: AnyObject) {
        guard let method = class_getClassMethod(cls, selector) else { return }
        typealias OneArgument = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        unsafeBitCast(method_getImplementation(method), to: OneArgument.self)(cls, selector, argument)
    }
}

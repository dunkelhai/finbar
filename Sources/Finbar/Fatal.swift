import AppKit

/// Reports a fatal problem and exits. When launched from Finder (no terminal),
/// the message is shown in an alert so it is not lost.
enum Fatal {
    static func exit(_ message: String, code: Int32 = 1) -> Never {
        FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
        if isatty(STDERR_FILENO) == 0 {
            NSApplication.shared.setActivationPolicy(.accessory)
            let alert = NSAlert()
            alert.messageText = "Finbar can't start"
            alert.informativeText = message
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        Darwin.exit(code)
    }
}

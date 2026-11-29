import AppKit

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// A regular app: Dock icon, application menu and a main window. The window opens on demand.
application.setActivationPolicy(.regular)
application.run()

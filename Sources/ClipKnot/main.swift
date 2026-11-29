import AppKit

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// Starts as a menu-bar app without a Dock icon (also when started at login). The main window
// switches the app to a regular one for as long as it is open.
application.setActivationPolicy(.accessory)
application.run()

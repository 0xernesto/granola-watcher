/// Runs Granola Watcher as a menu bar app without a Dock icon.
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

import AppKit

let app = NSApplication.shared
let delegate = Takt()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()

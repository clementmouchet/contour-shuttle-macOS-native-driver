import AppKit

DriverRelaunch.runHelperIfRequested()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(CommandLine.arguments.contains("--background") ? .prohibited : .regular)
app.run()

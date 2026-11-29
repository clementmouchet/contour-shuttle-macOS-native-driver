import AppKit

enum AppHelp {
    static func install(in menuBar: NSMenu) {
        let menu = NSMenu(title: "Help")
        let guide = menu.addItem(
            withTitle: "Shuttle OSS Help",
            action: #selector(NSApplication.showHelp(_:)),
            keyEquivalent: "?"
        )
        guide.target = NSApp

        let item = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        item.submenu = menu
        menuBar.addItem(item)
        NSApp.helpMenu = menu
    }
}

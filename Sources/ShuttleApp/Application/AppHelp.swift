import AppKit

enum AppHelp {
    static func install(in menuBar: NSMenu) {
        let title = String(localized: "Help")
        let menu = NSMenu(title: title)
        let guide = menu.addItem(
            withTitle: String(localized: "Shuttle OSS Help"),
            action: #selector(NSApplication.showHelp(_:)),
            keyEquivalent: "?"
        )
        guide.target = NSApp

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        menuBar.addItem(item)
        NSApp.helpMenu = menu
    }
}

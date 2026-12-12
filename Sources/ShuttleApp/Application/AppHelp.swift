import AppKit

final class AppHelp: NSObject {
    private static let actions = AppHelp()

    static func install(in menuBar: NSMenu) {
        let title = String(localized: "Help")
        let menu = NSMenu(title: title)
        let guide = menu.addItem(
            withTitle: String(localized: "Shuttle OSS Help"),
            action: #selector(NSApplication.showHelp(_:)),
            keyEquivalent: "?"
        )
        guide.target = NSApp
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "MCP Setup"),
                     action: #selector(showMCPSetup), keyEquivalent: "").target = actions
        menu.addItem(withTitle: String(localized: "Copy MCP Configuration"),
                     action: #selector(copyMCPConfiguration), keyEquivalent: "").target = actions
        menu.addItem(withTitle: String(localized: "Show Preset Skill in Finder"),
                     action: #selector(showPresetSkill), keyEquivalent: "").target = actions
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Agent Edit Setup"),
                     action: #selector(showAgentEditSetup), keyEquivalent: "").target = actions

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        menuBar.addItem(item)
        NSApp.helpMenu = menu
    }

    @objc private func showMCPSetup() {
        AgentSetupHelp.mcp.open()
    }

    @objc private func showAgentEditSetup() {
        AgentSetupHelp.acp.open()
    }

    @objc private func copyMCPConfiguration() {
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "shuttle-oss-mcp") else {
            NSSound.beep()
            return
        }
        let configuration = ["mcpServers": ["shuttle-oss": ["command": executable.path]]]
        guard let json = try? JSONSerialization.data(withJSONObject: configuration, options: [.prettyPrinted, .withoutEscapingSlashes]) else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: json, as: UTF8.self), forType: .string)
    }

    @objc private func showPresetSkill() {
        guard let folder = Bundle.main.url(forResource: "shuttle-presets", withExtension: nil, subdirectory: "AgentSkills") else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}

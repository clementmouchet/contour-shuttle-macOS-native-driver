import AppKit

enum AgentSetupHelp: String {
    case mcp = "mcp-setup"
    case acp = "agent-edit-setup"

    func open() {
        let book = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") as? String
        NSHelpManager.shared.openHelpAnchor(rawValue, inBook: book)
    }
}

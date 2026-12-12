import AppKit
import Carbon.HIToolbox
import Foundation

func testAppShortcutDiscovery() async throws {
    let source = AppShortcutSource(kind: .liveMenu, title: "Editor", url: nil)
    func item(_ command: String, path: [String], enabled: Bool? = nil) -> AppShortcutMatch {
        .init(command: command, menuPath: path, shortcut: Shortcut(keyCode: 0), source: source, isEnabled: enabled)
    }
    let format = item("Format Document", path: ["Edit", "Format"], enabled: false)
    let parseError = item("Next Parse Error", path: ["Goto"], enabled: false)
    let placeholder = item("Document Doesn’t Specify a DTD or XSD to Validate Against", path: ["Tools"])
    let menu = [item("Quit Editor", path: ["Editor"]), format, parseError, placeholder,
                item("Transform /tmp/private.xml", path: ["Transform"])]
    try expect(AppShortcutLookup.rankedMatches(menu, query: "Reformat Document") == [format] &&
               AppShortcutLookup.rankedMatches(menu, query: "Go to Next Error") == [parseError],
               "Match natural command names even when the live command is temporarily disabled")
    try expect(AppShortcutLookup.rankedMatches(menu, query: "Validate").isEmpty,
               "Exclude disabled status placeholders from command lookup")
    let suggestions = AppShortcutLookup.suggestions(from: menu, terms: ["format"])
    try expect(Set(suggestions.map(\.command)) == [format.command, parseError.command],
               "Keep editor commands and exclude lifecycle, status, and path-bearing entries")

    let localizedFormat = item("Dokument formatieren", path: ["Bearbeiten"])
    let localizedSearch = item("Suchen", path: ["Bearbeiten"])
    let localizedMenu = [localizedSearch, localizedFormat]
    try expect(AppShortcutLookup.suggestions(from: localizedMenu, terms: ["FORMATIEREN"]).first == localizedFormat,
               "Rank commands using the menu language and case-folded topic terms")

    let bundleID = "com.example.editor"
    let original = "Mettre en forme le document"
    let alternate = "Bearbeiten › Dokument formatieren"
    var menuReads = 0
    var documentationQueries: [String] = []
    let liveResult = await AppShortcutLookup.lookUp(bundleID: bundleID, queries: [original, alternate], live: { _ in
        menuReads += 1
        return DriverResponse(appMenuShortcuts: localizedMenu)
    }, documentation: { _, command in
        documentationQueries.append(command)
        return []
    })
    try expect(liveResult.query == original && liveResult.matches == [localizedFormat] &&
               menuReads == 1 && documentationQueries.isEmpty,
               "Look up alternate names in one live snapshot before consulting documentation")

    let help = AppShortcutMatch(command: "Mettre en forme le document", menuPath: nil, shortcut: Shortcut(keyCode: 0),
                                source: .init(kind: .bundledHelp, title: "Guide de référence", url: nil))
    let helpResult = await AppShortcutLookup.lookUp(bundleID: bundleID, queries: ["  ", original, alternate], live: { _ in
        DriverResponse(error: "App is closed")
    }, documentation: { _, command in
        documentationQueries.append(command)
        return command == original ? [help] : []
    })
    try expect(helpResult.matches == [help] && helpResult.liveMenuStatus == "App is closed" &&
               documentationQueries == [original], "Skip empty names and preserve ordered documentation fallback and provenance")
}

func testDocumentedShortcutTables() throws {
    let html = """
    <!doctype html><html><head><title>Editor shortcuts</title></head><body>
    <h2>Timeline</h2><table>
    <tr><th>Action</th><th>Windows</th><th>Shortcut (Mac)</th></tr>
    <tr><td>Jump Forward</td><td>Alt+Down Arrow</td><td>⇧⌘→</td></tr>
    <tr><td>Jump Backward</td><td>Alt+Up Arrow</td><td>Command + Shift + Left Arrow</td></tr>
    <tr><td>Open item</td><td>Enter</td><td>Enter on the numeric keypad</td></tr>
    <tr><td>Show Info</td><td>F5</td><td></td></tr>
    <tr><td>Timeline Pan</td><td>Ctrl + drag</td><td>Spacebar-drag</td></tr>
    </table></body></html>
    """
    let results = AppShortcutDocumentation.matches(in: Data(html.utf8))
    try expect(results.map(\.command) == ["Jump Forward", "Jump Backward", "Open item"],
               "Read the Mac column and skip gestures and missing shortcuts")
    let flags = UInt64(NSEvent.ModifierFlags([.command, .shift]).rawValue)
    try expect(results[0].shortcut == Shortcut(keyCode: UInt16(kVK_RightArrow), modifiers: flags),
               "Retain modifier and arrow glyphs in an HTML source with no charset metadata")
    try expect(results[1].shortcut.keyCode == kVK_LeftArrow && results[1].shortcut.modifiers == flags,
               "Read named modifiers and named keys")
    try expect(results[2].shortcut.keyCode == kVK_ANSI_KeypadEnter, "Keep keypad Enter distinct from Return")
    try expect(results.allSatisfy { $0.source == .init(kind: .bundledHelp, title: "Editor shortcuts", url: nil) },
               "Give each shortcut its bundled Help page title")

    let help = """
    <html><head><title>Editor Help</title></head><body>
    <table><tr><th>Action</th><th>Shortcut</th></tr><tr><td>Inspect</td><td>Control-Return</td></tr></table>
    <dl><dt>Hide panel</dt><dd><kbd>Command</kbd><kbd>Esc</kbd></dd></dl>
    <p>Choose Tools | Navigation | Jump Forward – or hit its keyboard shortcut, ⇧⌘→.</p>
    <p>Selecting Insert | Show Completions, or hitting its keyboard shortcut ⎋ (Escape), shows suggestions.</p>
    <p>Choose File | Recent Documents. The keyboard shortcut is application-dependent.</p>
    </body></html>
    """
    let local = AppShortcutDocumentation.matches(in: Data(help.utf8))
    try expect(local.map(\.command) == ["Inspect", "Hide panel", "Jump Forward", "Show Completions"],
               "Read shortcut tables, tagged definitions, and explicit shortcut prose")
    try expect(local[2].menuPath == ["Tools", "Navigation"] && local[2].shortcut.keyCode == kVK_RightArrow &&
               local[2].shortcut.modifiers == flags && local[3].shortcut.keyCode == kVK_Escape,
               "Keep the menu path and decode the shortcut glyphs in Help prose")
    try expect(local.allSatisfy { $0.source.kind == .bundledHelp && $0.source.title == "Editor Help" },
               "Expose the Help page title as the source")

    let affinity = """
    <table><tr><th>Action</th><th>Key</th></tr><tr><td>Switch Document</td><td>
    <x-osx><span class="key CTRL-TAG"></span><span class="key TAB-TAG"></span></x-osx>
    <x-win32><span class="key CTRL-TAG"></span>+<span class="key SHIFT-TAG"></span>+<span class="key TAB-TAG"></span></x-win32>
    </td></tr></table>
    """
    let mac = AppShortcutDocumentation.matches(in: Data(affinity.utf8))
    try expect(mac.map(\.shortcut.label) == ["⌃Tab"], "Decode only the Mac variant from Affinity 2’s platform markup")

    let calibre = """
    <h2>Keyboard shortcuts</h2><table>
    <tr><th>Keyboard shortcut</th><th>Action</th></tr>
    <tr><td><code>F2</code> (<code>Enter</code> for macOS)</td><td>Edit the selected field</td></tr>
    <tr><td>Alt+F3/Cmd+F3 for macOS</td><td>View specific format</td></tr>
    <tr><td>Alt+Shift+F4</td><td>Toggle Cover browser</td></tr>
    </table>
    """
    let library = AppShortcutDocumentation.matches(in: Data(calibre.utf8))
    try expect(library.map(\.command) == ["Edit the selected field", "View specific format", "Toggle Cover browser"],
               "Read Action titles from a shortcut-first table")
    try expect(library.map(\.shortcut.label) == ["Return", "⌘F3", "⌥⇧F4"],
               "Use the documented Mac alternatives and interpret Alt as Option")
    try expect(library.allSatisfy { $0.menuPath == ["Keyboard shortcuts"] },
               "Retain the Help section for the shortcut")
}

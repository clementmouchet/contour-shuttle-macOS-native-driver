import Foundation

func testShortcutGuideOrigins() throws {
    let files = FileManager.default
    let fixture = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: fixture) }
    let appURL = fixture.appendingPathComponent("Library Browser.app", isDirectory: true)
    let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
    let helpURL = contents.appendingPathComponent("Resources/LibraryBrowser.help", isDirectory: true)
    let helpContents = helpURL.appendingPathComponent("Contents", isDirectory: true)
    let helpLocalization = helpContents.appendingPathComponent("Resources/en.lproj", isDirectory: true)
    try files.createDirectory(at: helpLocalization, withIntermediateDirectories: true)
    func writePlist(_ values: [String: String], to directory: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        try data.write(to: directory.appendingPathComponent("Info.plist"))
    }
    try writePlist([
        "CFBundleIdentifier": "com.example.library-browser",
        "CFBundlePackageType": "APPL",
        "CFBundleDevelopmentRegion": "en",
        "CFBundleHelpBookFolder": "LibraryBrowser.help",
        "CFBundleGetInfoString": "Library Browser. Visit https://library-browser.example.com/product for details.",
        "HelpURL": "https://support.example.com/browser?platform=mac#shortcuts",
        "SUFeedURL": "https://updates.example.com/appcast.xml?channel=stable",
    ], to: contents)
    try writePlist([
        "CFBundleIdentifier": "com.example.library-browser.help",
        "CFBundlePackageType": "BNDL",
        "CFBundleDevelopmentRegion": "en",
        "HPDBookAccessPath": "index.html",
        "HPDBookRemoteURL": "https://help.example.com/docs/",
    ], to: helpContents)
    let titlePage = """
    <html><head><title>Library Browser Help</title></head><body>
    <table><tr><th>Action</th><th>Shortcut</th></tr><tr><td>Open Library</td><td>⌘F5</td></tr></table>
    <a href="https://manual.example.com/">User Manual</a>
    <a href="https://other.example.com/privacy">Privacy policy</a>
    <a href="relative-help.html">Technical support</a>
    <a href="http://vendor.example.com/legacy" rel="help">More</a></body></html>
    """
    try Data(titlePage.utf8).write(to: helpLocalization.appendingPathComponent("index.html"))
    let outsidePage = fixture.appendingPathComponent("outside.html")
    try Data(titlePage.replacingOccurrences(of: "Open Library", with: "Outside Help").utf8).write(to: outsidePage)
    try files.createSymbolicLink(at: helpLocalization.appendingPathComponent("shortcuts.html"), withDestinationURL: outsidePage)
    guard let app = Bundle(url: appURL), let root = AppShortcutDocumentation.helpRoot(for: app) else {
        try fail("Resolve the fixture application's registered Help bundle")
    }
    try expect(AppShortcutGuideOrigins.urls(for: app, helpRoot: root).map(\.absoluteString) == [
        "https://help.example.com/docs/",
        "https://support.example.com/browser?platform=mac#shortcuts",
        "https://library-browser.example.com/product",
        "https://manual.example.com/",
        "http://vendor.example.com/legacy",
    ], "Preserve supplied online Help and vendor URLs while excluding updater and unrelated links")
    let local = AppShortcutDocumentation.bundledMatches(in: root, app: app, layout: nil)
    try expect(local.map(\.command) == ["Open Library"] && local.first?.source.title == "Library Browser Help",
               "Read the localized bundled shortcut and skip pages outside the Help bundle")
}

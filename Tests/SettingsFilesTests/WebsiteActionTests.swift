import Foundation

func testWebsiteActionValidation() throws {
    let action = BindingAction(kind: .openWebsite, repeatsWhileHeld: true, repeatIntervalMilliseconds: 20,
                               websiteAddress: " \nhttps://example.com/a?b=c#d\t")
    try expect(action.websiteURL?.absoluteString == "https://example.com/a?b=c#d" && action.isAssigned,
               "Trim surrounding whitespace and keep the URL's query and fragment")
    try expect(action.repeatInterval(for: .button(1)) == nil, "Website launches stay one-shot even with a saved repeat interval")
    try expect(BindingAction.websiteURL(from: "http://example.com") != nil, "Recognize HTTP and HTTPS URLs")

    for unsupported in ["", "example.com", "https:///path", "file:///tmp/data", "mailto:test@example.com", "custom://example.com"] {
        let invalid = BindingAction(kind: .openWebsite, websiteAddress: unsupported)
        try expect(invalid.websiteURL == nil && !invalid.isAssigned, "Invalid or non-web address stays unassigned: \(unsupported)")
    }
}

func testWebsiteActionBackupCompatibility() throws {
    let website = BindingAction(kind: .openWebsite, websiteAddress: "https://example.com/")
    let shortcut = BindingAction(kind: .shortcut, shortcut: .arrow(1))
    var bindings = DeviceBindings()
    bindings[.button(1)] = website
    bindings[.button(2)] = shortcut
    let settings = MappingSettings(defaults: [ShuttleModel.express.rawValue: bindings])

    let native = try roundTrip(settings, format: .native)
    try expect(native.settings == settings && native.omitted == 0, "Native backups preserve website actions")
    for format in [SettingsFormat.v4, .v5] {
        let exported = try format.encode(settings)
        try expect(exported.omitted == 1, "Report the website action omitted by \(format.name)")
        let imported = try format.decode(exported.data)
        let restored = imported.settings.bindings(for: .express, profileID: nil)
        try expect(!restored[.button(1)].isAssigned && restored[.button(2)].shortcut == shortcut.shortcut,
                   "Keep supported neighboring actions in \(format.name) without assigning a replacement website action")
    }
}

import Foundation

private typealias Object = [String: Any]

private func request(_ server: inout MCPServer, _ method: String, params: Object = [:]) async throws -> Object {
    let message: Object = ["jsonrpc": "2.0", "id": "test", "method": method, "params": params]
    let line = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
    guard let response = await server.response(to: line) as? Object, response["id"] as? String == "test" else {
        try fail("Expected a response to \(method)")
    }
    return response
}

private func result(_ response: Object) throws -> Object {
    guard let result = response["result"] as? Object else { try fail("Expected a successful MCP response") }
    return result
}

private func start(_ server: inout MCPServer, version: String) async throws {
    let response = try await request(&server, "initialize", params: [
        "protocolVersion": version, "capabilities": [:] as Object,
        "clientInfo": ["name": "test-client", "version": "1"],
    ])
    let negotiated = try result(response)["protocolVersion"] as? String
    try expect(negotiated == version, "Negotiate the requested supported protocol version")
    let initialized = await server.response(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
    try expect(initialized == nil, "Notifications do not get replies")
}

private func call(_ server: inout MCPServer, _ name: String, arguments: Object = [:]) async throws -> Object {
    try result(await request(&server, "tools/call", params: ["name": name, "arguments": arguments]))
}

private func content(_ response: Object) throws -> Object {
    guard let content = response["structuredContent"] as? Object else { try fail("Expected structured content") }
    return content
}

private let toolNames: Set<String> = [
    "describe_preset_schema", "get_preset_starting_point", "list_presets", "lookup_app_shortcuts", "export_preset",
    "validate_backup", "preview_import", "search_app_shortcuts",
]

private func testToolDiscovery() async throws {
    var legacy = MCPServer(tools: PresetTools.make { MappingSettings() })
    try await start(&legacy, version: "2025-11-25")
    let tools = try result(await request(&legacy, "tools/list"))["tools"] as? [Object] ?? []
    try expect(Set(tools.compactMap { $0["name"] as? String }) == toolNames, "Discover all preset tools")
    try expect(tools.allSatisfy { ($0["annotations"] as? Object)?["readOnlyHint"] as? Bool == true },
               "Advertise the tools as read-only")

    var modern = MCPServer(tools: PresetTools.make { MappingSettings() })
    let metadata: Object = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                            "io.modelcontextprotocol/clientCapabilities": [:] as Object]
    let discovery = try result(await request(&modern, "server/discover", params: ["_meta": metadata]))
    try expect((discovery["capabilities"] as? Object)?["tools"] != nil, "Discover tools without legacy initialization")
    let listing = try result(await request(&modern, "tools/list", params: ["_meta": metadata]))
    try expect(listing["resultType"] as? String == "complete", "Modern clients receive a complete tool list")
    let modernTools = listing["tools"] as? [Object] ?? []
    try expect(Set(modernTools.compactMap { $0["name"] as? String }) == toolNames, "Both revisions expose the same tools")
}

private func testPresetSchema() async throws {
    var server = MCPServer(tools: PresetTools.make { try fail("Schema discovery should not read saved settings") })
    try await start(&server, version: "2025-11-25")

    let response = try content(await call(&server, "describe_preset_schema"))
    guard let format = response["file_format"] as? Object, let models = response["models"] as? [String: Object],
          let controls = response["controls"] as? [String: Object], let combinations = response["combinations"] as? Object,
          let actions = response["actions"] as? [String: Object], let fields = response["action_fields"] as? [String: Object],
          let example = response["example"] as? Object, let backup = example["backup"] as? Object else {
        try fail("Expected the native format, models, action catalog, and example backup")
    }
    try expect(format["version"] as? Int == SettingsFormat.nativeVersion &&
               format["extension"] as? String == "." + SettingsFormat.native.rawValue,
               "Advertise the version and file extension used by the native codec")
    try expect(Set(models.keys) == Set(ShuttleModel.allCases.map(\.rawValue)), "Describe every supported model")
    for model in ShuttleModel.allCases {
        let buttonKeys = (1...model.buttonCount).map { ShuttleControl.button($0).key }
        try expect(models[model.rawValue]?["button_keys"] as? [String] == buttonKeys,
                   "Advertise the native button keys for \(model.rawValue)")
    }
    let ringZones = controls["shuttle_zone"]?["keys"] as? [String: Int]
    try expect(ringZones?[ShuttleControl.shuttle(-7).key] == -7 && ringZones?[ShuttleControl.shuttle(7).key] == 7,
               "Describe both ends of the shuttle ring")
    let comboKeys = combinations["examples"] as? [String: String]
    try expect(comboKeys?["1+5|jog-right"] != nil, "Include a held-button wheel combination example")

    try expect(Set(actions.keys) == Set(ActionKind.allCases.map(\.rawValue)), "Describe every supported action kind")
    let directions = fields["scrollDirection"]?["enum"] as? [String] ?? []
    try expect(Set(directions) == Set(ScrollDirection.allCases.map(\.rawValue)), "Advertise the serialized scroll directions")
    let mouseFields = actions[ActionKind.mouse.rawValue]?["fields"] as? [String: Object]
    let mouseActions = mouseFields?["mouseAction"]?["enum"] as? [String] ?? []
    try expect(Set(mouseActions) == Set(MouseAction.allCases.map(\.rawValue)), "Advertise the serialized mouse actions")
    let shortcutFields = actions[ActionKind.shortcut.rawValue]?["fields"] as? [String: Object]
    let shortcutMembers = shortcutFields?["shortcut"]?["fields"] as? [String: Object]
    let keyCodeField = shortcutMembers?["keyCode"]
    try expect(keyCodeField?["ansi_printable_codes"] as? [String: Int] == Shortcut.ansiPrintableKeyCodes &&
               (keyCodeField?["named_codes"] as? [String: Int])?["Space"] == 49,
               "Describe the shared US ANSI and named shortcut key codes")

    let decoded = try SettingsFormat.native.decode(JSONSerialization.data(withJSONObject: backup)).settings
    let bindings = decoded.profiles.first?.devices[ShuttleModel.express.rawValue]
    let combo = ShuttleCombination(buttons: [1], wheel: .jog(1))
    try expect(bindings?[.button(3)].kind == .shortcut && bindings?.combinations?[combo]?.kind == .shortcut,
               "The example decodes to the described button and jog combination")
    guard let proposal = response["edit_proposal"] as? Object, let example = proposal["example"] as? Object else {
        try fail("Expected an approved edit proposal example")
    }
    let edits = try JSONDecoder().decode(PresetEditProposal.self, from: JSONSerialization.data(withJSONObject: example))
    guard let copy = edits.operations.first, let binding = edits.operations.last else {
        try fail("Expected a copy with customized bindings")
    }
    try expect(edits.version == PresetEditProposal.currentVersion && edits.operations.count == 2 &&
               copy.kind == .duplicateProfile && copy.newProfileID?.uuidString == binding.profileID &&
               binding.kind == .binding && binding.trigger == "button-7",
               "The approved edit example decodes and directs the mapping to the new preset")
    let unexpectedArguments = try await call(&server, "describe_preset_schema", arguments: ["path": "/unused"])
    try expect(unexpectedArguments["isError"] as? Bool == true, "Reject arguments for schema discovery")
}

private func testLegacyTextResult() async throws {
    var server = MCPServer(tools: PresetTools.make { MappingSettings() })
    try await start(&server, version: "2025-03-26")
    let response = try await call(&server, "list_presets")
    let blocks = response["content"] as? [Object]
    guard let text = blocks?.first?["text"] as? String,
          let payload = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object else {
        try fail("Expected a JSON text result for the legacy client")
    }
    try expect((payload["profiles"] as? [Object])?.isEmpty == true, "The text result exposes the tool data")
}

private func testListAndExport() async throws {
    let baseID = "com.example.editor"
    let alternateID = "editor-alternate"
    let scroll = BindingAction.shuttleScroll(direction: .right)
    let combo = ShuttleCombination(buttons: [1], wheel: .shuttle(3))
    var fallback = DeviceBindings()
    fallback.combinations = [combo: scroll]
    var base = DeviceBindings()
    base[.button(3)] = BindingAction(kind: .macro, macroID: "switch")
    let macro = VendorMacro(id: "switch", name: "Switch preset", groups: [[
        MacroStep(action: BindingAction(kind: .switchProfile, profileTarget: alternateID)),
    ]])
    let profiles = [
        AppProfile(id: baseID, name: "Example Editor", devices: ["express": base]),
        AppProfile(id: alternateID, name: "Alternate", devices: ["express": DeviceBindings()], targetBundleID: baseID),
        AppProfile(id: "com.example.other", name: "Other", devices: ["express": DeviceBindings()]),
    ]
    let settings = MappingSettings(defaults: ["express": fallback], profiles: profiles, macros: [macro])
    var server = MCPServer(tools: PresetTools.make { settings })
    try await start(&server, version: "2025-11-25")

    let listed = try content(await call(&server, "list_presets"))["profiles"] as? [Object] ?? []
    try expect(Set(listed.compactMap { $0["id"] as? String }) == Set(profiles.map(\.id)), "List the saved presets")
    let baseSummary = listed.first { $0["id"] as? String == baseID }
    try expect(baseSummary?["automatic_models"] as? [String] == ["express"], "Resolve automatic selection by model")

    let exported = try content(await call(&server, "export_preset", arguments: ["profile_id": baseID]))
    guard let backup = exported["backup"] as? Object else { try fail("Expected a native backup object") }
    let decoded = try SettingsFormat.native.decode(JSONSerialization.data(withJSONObject: backup)).settings
    try expect(decoded.profiles.map(\.id) == [baseID, alternateID] && decoded.macros == [macro],
               "Export the requested profile and its ordinary action dependencies")
    let bindings = decoded.profile(withID: baseID)?.devices["express"]
    try expect(decoded.defaults.isEmpty && bindings?.combinations == [combo: scroll] && bindings?.inheritsCombinations == false,
               "Capture inherited combinations without exporting all global mappings")
}

private func testPresetStartingPoint() async throws {
    let tool = "get_preset_starting_point"
    var blankServer = MCPServer(tools: PresetTools.make { try fail("Blank starting point should not read saved settings") })
    try await start(&blankServer, version: "2025-11-25")
    let blank = try content(await call(&blankServer, tool, arguments: ["starting_point": "blank"]))
    guard let blankBackup = blank["backup"] as? Object, let blankID = blank["profile_id"] as? String else {
        try fail("Expected a native starting profile")
    }
    let blankSettings = try SettingsFormat.native.decode(JSONSerialization.data(withJSONObject: blankBackup)).settings
    let emptyProfile = blankSettings.profile(withID: blankID)
    try expect(blankSettings.profiles.count == 1 && blankSettings.defaults.isEmpty && emptyProfile?.bundleID == "" &&
               emptyProfile?.devices.count == ShuttleModel.allCases.count, "Give blank presets their own identity and all models by default")
    for model in ShuttleModel.allCases {
        let bindings = emptyProfile?.devices[model.rawValue]
        try expect(bindings?.inheritsCombinations == false && bindings?.combinations?.isEmpty == true &&
                   ShuttleControl.standard(for: model).allSatisfy { bindings?[$0].isAssigned == false },
                   "The blank profile suppresses the installation's mappings and combinations")
    }
    let missing = try await call(&blankServer, tool)
    let badModels = try await call(&blankServer, tool, arguments: ["starting_point": "blank", "models": ["express", "express"]])
    try expect(missing["isError"] as? Bool == true && badModels["isError"] as? Bool == true,
               "Require a starting point and reject duplicate device models")

    let combo = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let shortcut = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: 49))
    let macro = VendorMacro(id: "switch", name: "Switch preset", groups: [[
        MacroStep(action: BindingAction(kind: .switchProfile, profileTarget: "alternate")),
    ]])
    var fallback = DeviceBindings.editingDefaults
    fallback[.button(3)] = shortcut
    fallback.combinations = [combo: BindingAction(kind: .macro, macroID: macro.id)]
    let settings = MappingSettings(defaults: ["express": fallback], profiles: [
        AppProfile(id: "alternate", name: "Alternate", devices: ["express": DeviceBindings(), "proV2": DeviceBindings()]),
        AppProfile(id: "other", name: "Unrelated", devices: ["express": DeviceBindings()]),
    ], macros: [macro])
    var server = MCPServer(tools: PresetTools.make { settings })
    try await start(&server, version: "2025-11-25")
    let inherited = try content(await call(&server, tool, arguments: [
        "starting_point": "all_applications", "models": ["express"],
    ]))
    guard let backup = inherited["backup"] as? Object, let profileID = inherited["profile_id"] as? String,
          let devices = inherited["devices"] as? Object else { try fail("Expected portable and inheriting device maps") }
    let liveMaps = try JSONDecoder().decode([String: DeviceBindings].self, from: JSONSerialization.data(withJSONObject: devices))
    let portable = try SettingsFormat.native.decode(JSONSerialization.data(withJSONObject: backup)).settings
    let portableMap = portable.profile(withID: profileID)?.devices["express"]
    try expect(liveMaps == ["express": settings.profileSeedBindings(for: .express)],
               "The live seed copies All Applications and inherits its shared combinations")
    try expect(portableMap?[.button(3)] == shortcut && portableMap?.combinations == fallback.combinations &&
               portableMap?.inheritsCombinations == false, "The portable seed preserves the effective combination snapshot")
    try expect(portable.defaults.isEmpty && portable.macros == [macro] && portable.profiles.map(\.id) == [profileID, "alternate"] &&
               portable.profiles.allSatisfy { Set($0.devices.keys) == ["express"] },
               "Include only scoped maps and their macro and profile dependencies")
    let listed = try content(await call(&server, "list_presets"))["profiles"] as? [Object]
    try expect(listed?.compactMap { $0["id"] as? String } == ["alternate", "other"], "Keep the starter out of saved settings")
}

private func testPreviewAndValidate() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let native = directory.appendingPathComponent("changes.contourshuttle")
    let invalid = directory.appendingPathComponent("invalid.contourshuttle")
    let original = AppProfile(id: "com.example.editor", name: "Saved name", devices: ["express": DeviceBindings()])
    let current = MappingSettings(profiles: [original])
    var incoming = original
    incoming.name = "Incoming name"
    incoming.devices["express"]?[.button(1)] = BindingAction(kind: .typeText, text: "Hello")
    let update = MappingSettings(profiles: [incoming])
    let bytes = try SettingsFormat.native.encode(update).data
    try bytes.write(to: native)
    try Data("{}".utf8).write(to: invalid)
    var server = MCPServer(tools: PresetTools.make { current })
    try await start(&server, version: "2025-11-25")

    let validated = try content(await call(&server, "validate_backup", arguments: ["path": native.path]))
    try expect(validated["valid"] as? Bool == true && validated["profile_count"] as? Int == 1, "Validate a native backup")

    let preview = try content(await call(&server, "preview_import", arguments: ["path": native.path]))
    let changes = preview["profile_changes"] as? [Object] ?? []
    let modelChanges = changes.first?["model_changes"] as? [Object]
    try expect(changes.count == 1 && changes.first?["name"] as? String == original.name &&
               modelChanges?.first?["model"] as? String == "express",
               "Preview the real merge, including the retained name and changed device")

    let invalidResult = try await call(&server, "validate_backup", arguments: ["path": invalid.path])
    try expect(invalidResult["isError"] as? Bool == true, "Reject an invalid native backup as a tool error")
    let missingArgument = try await call(&server, "export_preset")
    try expect(missingArgument["isError"] as? Bool == true, "Reject a missing profile ID as a tool error")

    let bytesAfterPreview = try Data(contentsOf: native)
    try expect(bytesAfterPreview == bytes, "Tools leave the source file untouched")
    let listedAfterPreview = try content(await call(&server, "list_presets"))["profiles"] as? [Object] ?? []
    try expect(listedAfterPreview.first?["name"] as? String == original.name, "Preview does not apply the import")
}

private func testShortcutLookup() async throws {
    let bundleID = "com.example.editor"
    let profileID = "editor-alternate"
    let live = AppShortcutMatch(
        command: "Split Layer", menuPath: ["Edit"], shortcut: Shortcut(keyCode: 7, modifiers: 1 << 20),
        source: .init(kind: .liveMenu, title: "Edit › Split Layer", url: nil)
    )
    let help = AppShortcutMatch(
        command: "Split selected layers", menuPath: nil, shortcut: Shortcut(keyCode: 8, modifiers: 1 << 20),
        source: .init(kind: .bundledHelp, title: "Example Help", url: nil)
    )
    let settings = MappingSettings(profiles: [.init(id: profileID, name: "Alternate", devices: [:], targetBundleID: bundleID)])
    var documentationRequests: [String] = []
    var server = MCPServer(tools: PresetTools.make(lookUpShortcuts: { id, query in
        await AppShortcutLookup.lookUp(bundleID: id, query: query, live: { _ in
            query == "Edit > Split Layer" ? DriverResponse(appMenuShortcuts: [live]) : DriverResponse(error: "App is closed")
        }, documentation: { id, query in
            documentationRequests.append(id)
            return AppShortcutLookup.rankedMatches([help], query: query)
        })
    }, loadSettings: { settings }))
    try await start(&server, version: "2025-11-25")

    let fromMenu = try content(await call(&server, "lookup_app_shortcuts", arguments: [
        "profile_id": profileID, "query": "Edit > Split Layer",
    ]))
    let menuMatches = fromMenu["matches"] as? [Object]
    try expect(fromMenu["bundle_id"] as? String == bundleID && documentationRequests.isEmpty,
               "Resolve the saved profile's target app and prefer its live menu")
    try expect((menuMatches?.first?["shortcut"] as? Object)?["keyCode"] as? Int == 7 &&
               (menuMatches?.first?["source"] as? Object)?["kind"] as? String == "liveMenu",
               "Return the live native shortcut and its source")

    let fromHelp = try content(await call(&server, "lookup_app_shortcuts", arguments: [
        "bundle_id": bundleID, "query": "Split Layer",
    ]))
    let helpMatches = fromHelp["matches"] as? [Object]
    try expect(documentationRequests == [bundleID] && fromHelp["live_menu_status"] as? String == "App is closed" &&
               (helpMatches?.first?["source"] as? Object)?["kind"] as? String == "bundledHelp",
               "Fall back to a shortcut from bundled Help when the app is closed")

    let invalid = try await call(&server, "lookup_app_shortcuts", arguments: ["bundle_id": "https://example.com", "query": "Split Layer"])
    try expect(invalid["isError"] as? Bool == true && documentationRequests == [bundleID],
               "Reject a URL as the lookup target")
}

private func testWorkflowShortcutSearch() async throws {
    let bundleID = "net.kovidgoyal.calibre"
    let profileID = "library"
    let menuSource = AppShortcutSource(kind: .liveMenu, title: "calibre", url: nil)
    let helpSource = AppShortcutSource(kind: .bundledHelp, title: "Library Help", url: nil)
    let open = AppShortcutMatch(command: "View book", menuPath: ["Books"], shortcut: Shortcut(keyCode: 9), source: menuSource)
    let privateFile = AppShortcutMatch(command: "View book", menuPath: ["/tmp/private"], shortcut: Shortcut(keyCode: 2), source: menuSource)
    let duplicate = AppShortcutMatch(command: "View book", menuPath: nil, shortcut: Shortcut(keyCode: 3), source: helpSource)
    let details = AppShortcutMatch(command: "Show Book details", menuPath: nil, shortcut: Shortcut(keyCode: 34), source: helpSource)
    let settings = MappingSettings(profiles: [.init(id: profileID, name: "Library", devices: [:], targetBundleID: bundleID)])
    var helpRequests = 0
    var server = MCPServer(tools: PresetTools.make(searchShortcuts: { id, terms in
        await AppShortcutLookup.discover(bundleID: id, terms: terms, live: { _ in
            DriverResponse(appMenuShortcuts: [open, privateFile])
        }, documentation: { _ in
            helpRequests += 1
            return [duplicate, details]
        })
    }, loadSettings: { settings }))
    try await start(&server, version: "2025-11-25")
    let result = try content(await call(&server, "search_app_shortcuts", arguments: [
        "profile_id": profileID, "terms": ["books", "view"],
    ]))
    let matches = result["matches"] as? [Object] ?? []
    try expect(result["bundle_id"] as? String == bundleID && helpRequests == 1, "Resolve the target and consult bundled Help once")
    try expect(matches.compactMap { $0["command"] as? String } == [open.command, details.command],
               "Prefer live keys, supplement the workflow from bundled Help, and exclude private paths")
    try expect(matches.compactMap { ($0["source"] as? Object)?["kind"] as? String } == ["liveMenu", "bundledHelp"],
               "Preserve the source of each workflow result")
    let invalid = try await call(&server, "search_app_shortcuts", arguments: ["bundle_id": bundleID, "terms": [] as [String]])
    try expect(invalid["isError"] as? Bool == true && helpRequests == 1, "Invalid searches do not consult the app or bundled Help")
}

private func testShortcutDocumentationReferences() async throws {
    let bundleID = "com.example.reader"
    let profileID = "reader"
    let guideURL = "https://docs.example.com/reader/keys.html#library"
    let settings = MappingSettings(profiles: [.init(id: profileID, name: "Reader", devices: [:], targetBundleID: bundleID)])
    let tools = PresetTools.make(lookUpShortcuts: { id, query in
        .init(bundleID: id, query: query, matches: [], liveMenuStatus: "App is closed")
    }, searchShortcuts: { id, terms in
        .init(bundleID: id, terms: terms, matches: [], liveMenuStatus: "App is closed")
    }, documentationURLs: { id in
        id == bundleID ? [guideURL].compactMap(URL.init(string:)) : []
    }, loadSettings: { settings })
    var server = MCPServer(tools: tools)
    try await start(&server, version: "2025-11-25")

    let requests: [(String, Object)] = [
        ("lookup_app_shortcuts", ["bundle_id": bundleID, "query": "Open Library"]),
        ("search_app_shortcuts", ["profile_id": profileID, "terms": ["library"]]),
    ]
    for (tool, arguments) in requests {
        let response = try content(await call(&server, tool, arguments: arguments))
        try expect(response["bundle_id"] as? String == bundleID &&
                   (response["matches"] as? [Object])?.isEmpty == true &&
                   response["documentation_urls"] as? [String] == [guideURL],
                   "Return documentation URLs even when shortcut lookup has no local matches")
    }

    let uninstalled = try content(await call(&server, "lookup_app_shortcuts", arguments: [
        "bundle_id": "com.example.uninstalled", "query": "Open Library",
    ]))
    try expect((uninstalled["documentation_urls"] as? [String])?.isEmpty == true,
               "Return an empty reference list when metadata is unavailable")

    var legacy = MCPServer(tools: tools)
    try await start(&legacy, version: "2025-03-26")
    for (tool, arguments) in requests {
        let response = try await call(&legacy, tool, arguments: arguments)
        let blocks = response["content"] as? [Object]
        guard let text = blocks?.first?["text"] as? String,
              let payload = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object else {
            try fail("Expected a JSON text result for the legacy client")
        }
        try expect(payload["documentation_urls"] as? [String] == [guideURL], "Include documentation URLs in the text result")
    }
}

let tests: [(String, () async throws -> Void)] = [
    ("Discovers all tools with both MCP lifecycles", testToolDiscovery),
    ("Describes the native preset format and returns a valid example", testPresetSchema),
    ("Returns a JSON text block for legacy MCP clients", testLegacyTextResult),
    ("Lists saved presets and exports transitive dependencies", testListAndExport),
    ("Seeds a blank or inheriting native preset without saving it", testPresetStartingPoint),
    ("Validates backups and previews imports without applying them", testPreviewAndValidate),
    ("Looks up the selected app and preserves shortcut provenance", testShortcutLookup),
    ("Searches workflow shortcuts using the app menu and bundled Help", testWorkflowShortcutSearch),
    ("Returns documentation links in both shortcut tools and MCP result formats", testShortcutDocumentationReferences),
    ("Reads macOS shortcuts and provenance from documented tables", testDocumentedShortcutTables),
    ("Discovers documentation from installed application metadata", testShortcutGuideOrigins),
    ("Discovers app commands and excludes menu status and private paths", testAppShortcutDiscovery),
]

print("Shuttle OSS MCP")
var passed = 0
for (name, test) in tests {
    do {
        try await test()
        passed += 1
        print("  PASS \(name)")
    } catch {
        FileHandle.standardError.write(Data("  FAIL \(name): \(error)\n".utf8))
    }
}
print("  \(passed) of \(tests.count) passed")
if passed != tests.count { exit(EXIT_FAILURE) }

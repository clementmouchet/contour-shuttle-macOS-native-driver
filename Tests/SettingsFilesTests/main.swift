import CoreGraphics
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ description: String) {
    precondition(condition(), description)
}

func roundTrip(_ settings: MappingSettings, format: SettingsFormat) throws -> LegacyImport {
    let encoded = try format.encode(settings)
    return try format.decode(encoded.data)
}

let premiereID = "com.adobe.PremierePro.26"
let afterEffectsID = "com.adobe.AfterEffects.application"
let negativeReturn = ShuttleControl.shuttleTransition(from: -1, to: 0)
let positiveReturn = ShuttleControl.shuttleTransition(from: 1, to: 0)

var pro = DeviceBindings()
pro[.jog(-1)] = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Previous frame")
pro[negativeReturn] = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: 40), repeatsWhileHeld: false)
pro[.shuttle(7)] = BindingAction(
    kind: .shortcut, shortcut: .arrow(1), repeatIntervalMilliseconds: 33
)
pro[.button(1)] = BindingAction(kind: .shortcut, shortcut: .arrow(-1), repeatIntervalMilliseconds: 22)
pro[.button(2)] = BindingAction(kind: .shortcut, shortcut: .arrow(1), repeatIntervalMilliseconds: 1)
pro[.button(3)] = BindingAction(kind: .shortcut, shortcut: .arrow(1))
pro[.button(15)] = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: 0), legacyRepeatCount: -1)
let premiere = AppProfile(id: premiereID, name: "Premiere", devices: [ShuttleModel.proV2.rawValue: pro])
let profileOnly = MappingSettings(profiles: [premiere])

for format in SettingsFormat.allCases {
    let restored = try roundTrip(profileOnly, format: format)
    let controls = restored.settings.bindings(for: .proV2, profileID: premiereID.lowercased())
    expect(restored.omitted == 0, "Recognized bindings survive \(format.name)")
    expect(restored.settings.defaults.isEmpty, "A single profile export leaves fallback mappings alone")
    expect(restored.settings.profiles.count == 1, "Profile count round-trips")
    expect(controls[.shuttle(7)].repeatIntervalMilliseconds == 33, "Retain repeat interval")
    expect(controls[.jog(-1)].note == "Previous frame", "Retain description")
    expect(controls[negativeReturn].shortcut?.keyCode == 40, "Retain directional return to center")
    expect(controls[.button(1)].repeatInterval(for: .button(1)) == 22, "Retain fixed-rate button repetition")
    expect(controls[.button(2)].repeatInterval(for: .button(2)) == 1, "Retain fastest button repetition")
    expect(controls[.button(3)].repeatInterval(for: .button(3)) == nil, "Untimed buttons still fire once")
    expect(controls[.button(15)].holdsShortcut, "Retain held shortcut on physical button 15")
    expect(controls[.button(15)].repeatInterval(for: .button(15)) == nil, "A held key needs no repeat timer")
}

let native = try roundTrip(profileOnly, format: .native)
expect(native.settings == profileOnly, "Native backup preserves exact settings")

var originalPro = DeviceBindings()
originalPro[.button(13)] = pro[.button(3)]
var bothProModels = premiere
bothProModels.devices[ShuttleModel.proV1.rawValue] = originalPro
let bothProSettings = MappingSettings(profiles: [bothProModels])
for format in [SettingsFormat.native, .v4] {
    let restored = try roundTrip(bothProSettings, format: format).settings
    expect(restored.bindings(for: .proV1, profileID: premiereID)[.button(13)].shortcut == pro[.button(3)].shortcut,
           "Keep the original ShuttlePRO profile in \(format.name)")
    expect(restored.bindings(for: .proV2, profileID: premiereID)[.button(15)].holdsShortcut,
           "Keep the Pro v2 profile independent in \(format.name)")
}

let v5BothProModels = try SettingsFormat.v5.encode(bothProSettings)
let v5SupportedModels = try SettingsFormat.v5.decode(v5BothProModels.data)
expect(v5BothProModels.omitted == 1, "Report v1-specific v5 export omissions")
expect(v5SupportedModels.settings.profiles.first?.devices.keys.sorted() == [ShuttleModel.proV2.rawValue],
       "Do not export the original ShuttlePRO profile as Pro v2")
expect(!v5SupportedModels.settings.bindings(for: .proV2, profileID: premiereID)[.button(13)].isAssigned,
       "Export never merges v1 mappings into v2")

let jump = ShuttleControl.shuttleTransition(from: -3, to: 0)
let reverseJump = ShuttleControl.shuttleTransition(from: 0, to: -3)
var jumpSettings = MappingSettings()
jumpSettings.set(pro[negativeReturn], for: jump, model: .express, profileID: nil)
for format in [SettingsFormat.native, .v5] {
    let restored = try roundTrip(jumpSettings, format: format).settings
    let bindings = restored.bindings(for: .express, profileID: nil)
    expect(bindings[jump].shortcut?.keyCode == 40, "A direct jump to center survives \(format.name)")
    expect(!bindings[reverseJump].isAssigned && !bindings[.shuttle(0)].isAssigned,
           "Reverse and position mappings remain independent")
    expect(!restored.bindings(for: .proV2, profileID: nil)[jump].isAssigned, "Device mappings remain independent")
}
let v4Jump = try SettingsFormat.v4.encode(jumpSettings)
expect(v4Jump.omitted == 1, "v4 export reports the nonadjacent transition")

let oldAction = try JSONDecoder().decode(
    BindingAction.self,
    from: Data(#"{"kind":"none","scrollDirection":"down","scrollLines":3,"repeatsWhileHeld":true}"#.utf8)
)
expect(oldAction.note == nil && oldAction.repeatIntervalMilliseconds == nil && oldAction.smoothShuttleScroll == nil,
       "Previously saved mappings decode")

let freshSettings = MappingSettings()
for model in ShuttleModel.allCases {
    let bindings = freshSettings.bindings(for: model, profileID: nil)
    for (direction, scrollDirection) in [(-1, ScrollDirection.up), (1, ScrollDirection.down)] {
        let jog = bindings[.jog(direction)]
        expect(jog.kind == .scroll && jog.scrollDirection == scrollDirection && jog.scrollLines == 1,
               "Jog defaults to one line of vertical scrolling per detent")

        var previousSpeed = 0.0
        for detent in 1...7 {
            let control = ShuttleControl.shuttle(direction * detent)
            let shuttle = bindings[control]
            expect(shuttle.usesSmoothShuttleScroll && shuttle.scrollDirection == scrollDirection,
                   "Shuttle defaults to smooth vertical scrolling")
            let speed = shuttle.shuttleScrollSpeed(for: control) ?? 0
            expect(speed > previousSpeed, "Outer shuttle zones scroll faster")
            previousSpeed = speed
        }
    }
    expect(!bindings[.shuttle(0)].isAssigned, "Centered shuttle leaves scrolling stopped")
}

let smoothScroll = BindingAction.shuttleScroll(direction: .down)
expect(smoothScroll.shuttleScrollSpeed(for: .shuttle(0)) == nil, "Smooth scrolling requires a noncenter zone")
expect(smoothScroll.shuttleScrollSpeed(for: positiveReturn) == nil, "Transition bindings stay discrete")
var customScroll = smoothScroll
customScroll.repeatIntervalMilliseconds = 100
expect(customScroll.shuttleScrollSpeed(for: .shuttle(7)) == nil && customScroll.repeatInterval(for: .shuttle(7)) == 100,
       "A configured line-repeat cadence keeps its interval")

var scrollMotion = ShuttleScrollMotion(targetSpeed: 1_850, now: 0)
let tick = ShuttleScrollMotion.tickInterval
let startingDelta = scrollMotion.advance(to: tick)
let settledDelta = (2...60).map { scrollMotion.advance(to: Double($0) * tick) }.last ?? 0
scrollMotion.targetSpeed = 80
let inwardDelta = scrollMotion.advance(to: 61 * tick)
let slowDelta = (62...120).map { scrollMotion.advance(to: Double($0) * tick) }.last ?? 0
expect(startingDelta > 0 && settledDelta > startingDelta, "Pixel scrolling ramps up over several ticks")
expect(inwardDelta < settledDelta && slowDelta < inwardDelta && slowDelta > 0,
       "An inward zone change reduces speed gradually")

let existingDefaults = MappingSettings(defaults: [
    ShuttleModel.express.rawValue: pro,
    ShuttleModel.proV2.rawValue: DeviceBindings(),
])
let restoredDefaults = try roundTrip(existingDefaults, format: .native).settings
expect(restoredDefaults.bindings(for: .express, profileID: nil) == pro, "Preserve saved shortcut defaults")
expect(restoredDefaults.bindings(for: .proV2, profileID: nil) == DeviceBindings(), "Preserve explicitly empty defaults")

let current = MappingSettings(profiles: [
    AppProfile(id: premiereID.lowercased(), name: "Custom Premiere", devices: [
        ShuttleModel.express.rawValue: .editingDefaults,
        ShuttleModel.proV2.rawValue: DeviceBindings(),
    ]),
])
let merge = SettingsMerge(current: current, incoming: profileOnly)
expect(merge.replacementCount == 1, "Only the matching app and device need replacement")
expect(merge.settings.profiles.count == 1, "Bundle identifier matching is case-insensitive")
expect(merge.settings.bindings(for: .express, profileID: premiereID) == .editingDefaults, "Keep other devices")
expect(merge.settings.bindings(for: .proV2, profileID: premiereID) == pro, "Replace imported device")
expect(merge.profileTargetChanges.isEmpty, "Bundle identifier casing does not rebind a profile")

var rebound = premiere
rebound.name = "Rebound Editing Profile"
rebound.targetBundleID = afterEffectsID
let reboundBackup = try roundTrip(MappingSettings(profiles: [rebound]), format: .native).settings
let restoreBinding = SettingsMerge(current: profileOnly, incoming: reboundBackup)
expect(restoreBinding.replacementCount == 0, "A target-only import preserves the existing device mappings")
expect(restoreBinding.profileTargetChanges == [
    .init(name: premiere.name, oldBundleID: premiereID, newBundleID: afterEffectsID),
], "A native backup preview identifies a changed target and keeps the existing profile name")
expect(restoreBinding.settings.profiles(for: afterEffectsID).map(\.id) == [premiereID], "Restore the application binding")
for format in [SettingsFormat.v4, .v5] {
    let vendorSettings = try roundTrip(profileOnly, format: format).settings
    let vendorMerge = SettingsMerge(current: reboundBackup, incoming: vendorSettings)
    expect(vendorMerge.profileTargetChanges == [
        .init(name: rebound.name, oldBundleID: afterEffectsID, newBundleID: premiereID),
    ], "An import for the original app discloses retargeting a rebound profile")
    expect(vendorMerge.settings.profiles(for: premiereID).map(\.name) == [rebound.name],
           "Apply vendor mappings to the target application while keeping the profile name")
}

let shift = CGEventFlags.maskShift.rawValue
let option = CGEventFlags.maskAlternate.rawValue
let macro = VendorMacro(id: "test-macro", name: "Cycle Tools", groups: [
    [
        MacroStep(action: BindingAction(kind: .typeText, text: "Tool 🧭")),
        MacroStep(action: BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: 36)), delayMilliseconds: 75),
    ],
    [MacroStep(action: BindingAction(kind: .shortcut, shortcut: .arrow(1)))],
])
var actionBindings = DeviceBindings()
actionBindings[.button(1)] = BindingAction(kind: .openApplication, applicationPath: "/Applications/Test.app")
actionBindings[.button(2)] = BindingAction(kind: .mouse, mouseAction: .rightClick, modifierFlags: shift)
actionBindings[.button(3)] = BindingAction(kind: .system, systemAction: .volumeDown)
actionBindings[.button(4)] = BindingAction(kind: .typeText, text: "Line 1\nLine 2")
actionBindings[.button(5)] = BindingAction(kind: .modifier, modifierFlags: option)
actionBindings[.button(6)] = BindingAction(kind: .switchProfile)
actionBindings[.button(7)] = BindingAction(kind: .macro, macroID: macro.id)
let extended = MappingSettings(profiles: [
    AppProfile(id: premiereID, name: "Premiere", devices: [ShuttleModel.proV2.rawValue: actionBindings]),
    AppProfile(id: "alt", name: "Premiere Edit", devices: [ShuttleModel.proV2.rawValue: pro], targetBundleID: premiereID),
], macros: [macro])
for format in SettingsFormat.allCases {
    let restored = try roundTrip(extended, format: format).settings
    let profiles = restored.profiles(for: premiereID)
    expect(profiles.count == 2, "Keep profiles targeting the same application in \(format.name)")
    let buttons = restored.bindings(for: .proV2, profileID: profiles.first { $0.name == "Premiere" }?.id)
    expect(buttons[.button(1)].applicationPath == "/Applications/Test.app", "Retain application target in \(format.name)")
    expect(buttons[.button(2)].mouseAction == .rightClick, "Retain native mouse action")
    expect(buttons[.button(2)].modifierFlags == shift, "Retain mouse modifier")
    expect(buttons[.button(3)].systemAction == .volumeDown, "Retain system control")
    expect(buttons[.button(4)].text == "Line 1\nLine 2", "Retain typed text")
    expect(buttons[.button(5)].modifierFlags == option, "Retain modifier-only action")
    expect(buttons[.button(6)].kind == .switchProfile, "Retain switch-profile action")
    let restoredMacro = restored.macros?.first { $0.id == buttons[.button(7)].macroID }
    expect(restoredMacro?.groups.count == 2, "Retain per-activation macro groups")
    expect(restoredMacro?.groups.first?.first?.action.text == "Tool 🧭", "Retain macro text action")
    expect(restoredMacro?.groups.first?.last?.delayMilliseconds == 75, "Retain inter-step delay")
}

let oneShotSystemActions = SystemAction.allCases.filter {
    [.desktop, .session, .power].contains($0.category)
}
var systemBindings = DeviceBindings()
for (index, systemAction) in oneShotSystemActions.enumerated() {
    let control = ShuttleControl.button(index + 1)
    let action = BindingAction(kind: .system, repeatIntervalMilliseconds: 100, systemAction: systemAction)
    expect(action.repeatInterval(for: control) == nil, "\(systemAction.title) fires once even with a saved repeat interval")
    systemBindings[control] = action
}
let systemSettings = MappingSettings(defaults: [ShuttleModel.proV2.rawValue: systemBindings])
let restoredSystemControls = try roundTrip(systemSettings, format: .native).settings
expect(restoredSystemControls == systemSettings, "Keep all new system controls in native backups")
for format in [SettingsFormat.v4, .v5] {
    let encoded = try format.encode(systemSettings)
    expect(encoded.omitted == oneShotSystemActions.count, "Report unsupported system controls in \(format.name)")
}

let conflictingMacros = SettingsMerge(
    current: MappingSettings(macros: [VendorMacro(id: macro.id, name: "Older macro", groups: [[]])]),
    incoming: MappingSettings(macros: [macro])
)
expect(conflictingMacros.macroCount == 1 && conflictingMacros.replacementCount == 1, "Report macro replacement")
expect(conflictingMacros.settings.macros == [macro], "Refresh imported macro without duplicating it")

let defaultMacro = VendorMacro(id: "default-macro", name: "Default", groups: macro.groups)
let unusedMacro = VendorMacro(id: "unused-macro", name: "Unused", groups: macro.groups)
var fallback = DeviceBindings()
fallback[.button(1)] = BindingAction(kind: .macro, macroID: defaultMacro.id)
var archive = extended
archive.defaults = [ShuttleModel.express.rawValue: fallback]
archive.macros = [macro, defaultMacro, unusedMacro]
let importFile = LegacyImport(settings: archive, omitted: 2)
let selectedImport = importFile.selecting(profileIDs: [premiereID], includeDefaults: false)
expect(selectedImport.settings.profiles == [extended.profiles[0]], "Select just one profile among profiles for the same app")
expect(selectedImport.settings.defaults.isEmpty, "Selected profiles leave the fallback mappings alone")
expect(selectedImport.settings.macros == [macro], "Carry the selected profile's macros")
expect(selectedImport.omitted == 2, "Keep the original file's omissions count")
let withFallback = importFile.selecting(profileIDs: [premiereID], includeDefaults: true)
expect(withFallback.settings.defaults == archive.defaults, "Include fallback mappings when explicitly selected")
expect(withFallback.settings.macros == [macro, defaultMacro], "Carry the fallback mappings' macros too")
let baseline = MappingSettings(defaults: archive.defaults, profiles: [extended.profiles[1]])
let selectionMerge = SettingsMerge(current: baseline, incoming: selectedImport.settings)
expect(selectionMerge.settings.defaults == archive.defaults, "Merging selected profiles preserves fallback mappings")
expect(selectionMerge.settings.profile(withID: "alt") == extended.profiles[1], "Merging selected profiles preserves unselected profiles")

for format in SettingsFormat.allCases {
    do {
        _ = try format.decode(Data("invalid".utf8))
        preconditionFailure("Malformed \(format.name) must be rejected")
    } catch SettingsFileError.invalidFormat {
        // A failed import must leave existing settings untouched.
    }
}

let v4WheelArchive: [String: Any] = ["settings": ["version": 3, "apps": [[
    "category": "Global Settings", "devices": [
        "xp": ["actions": ["00": ["cmd": 16], "02": ["cmd": 6], "19": ["cmd": 8, "key": 255]]],
        "sp2": ["actions": ["01": ["cmd": 17], "02": ["cmd": 6], "12": ["cmd": 0]]],
    ],
]]]]
let v4WheelImport = try LegacyV4.decode(
    PropertyListSerialization.data(fromPropertyList: v4WheelArchive, format: .binary, options: 0)
)
expect(v4WheelImport.omitted == 0, "Import the v4 shuttle scroll wheel mode without omissions")
func expectScrollWheel(_ settings: MappingSettings, profileID: String? = nil) {
    for model in ShuttleModel.allCases {
        let device = settings.bindings(for: model, profileID: profileID)
        for position in (-7...7) where position != 0 {
            let control = ShuttleControl.shuttle(position)
            expect(device[control].usesSmoothShuttleScroll, "Wheel mode activates every noncentral detent")
            expect(device[control].scrollDirection == (position < 0 ? .up : .down), "Wheel mode keeps vertical directions")
        }
        expect(!device[.shuttle(0)].isAssigned, "The center has no scroll action")
    }
}
expectScrollWheel(v4WheelImport.settings)
let v4WheelReexport = try LegacyV4.encode(v4WheelImport.settings)
expect(v4WheelReexport.omitted == 0, "Export a complete wheel using the v4 mode selector")
let v4WheelRoundTrip = try LegacyV4.decode(v4WheelReexport.data)
expectScrollWheel(v4WheelRoundTrip.settings)
expect(v4WheelRoundTrip.settings.bindings(for: .express, profileID: nil)[.jog(-1)].scrollLines == 1,
       "Preserve the discrete jog mapping alongside v4 wheel mode")
let v5WheelRoundTrip = try roundTrip(v4WheelImport.settings, format: .v5)
expectScrollWheel(v5WheelRoundTrip.settings)
var v4MixedWheel = v4WheelImport.settings
v4MixedWheel.set(BindingAction(kind: .shortcut, shortcut: .arrow(1)), for: .shuttle(7), model: .express, profileID: nil)
let v4MixedExport = try LegacyV4.encode(v4MixedWheel)
let v4MixedReimport = try LegacyV4.decode(v4MixedExport.data).settings.bindings(for: .express, profileID: nil)
expect(v4MixedExport.omitted == 13, "Flag wheel zones converted to stepped scrolling in a mixed v4 ring")
expect(v4MixedReimport[.shuttle(7)].shortcut == .arrow(1), "Keep the custom shortcut in a mixed v4 ring")
expect(v4MixedReimport[.shuttle(6)].repeatsWhileHeld && !v4MixedReimport[.shuttle(6)].usesSmoothShuttleScroll,
       "Keep the scroll action with fixed repetition where v4 cannot encode the whole wheel mode")

let v5WheelDocument = Data(#"""
{
    "MajorVersion": 1,
    "ProfilesPreferences": [{
        "DeviceModel": "shuttlexpress", "DeviceType": "shuttle", "Name": "default", "Actions": [
            {"MouseButton": "DeviceDialLeft", "ActionType": "scroll_up", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0},
            {"MouseButton": "DeviceJogWheelZone-1", "ActionType": "scroll_up", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0, "Toggle": true},
            {"MouseButton": "DeviceJogWheelZone-2", "ActionType": "same_as_lower_value"},
            {"MouseButton": "DeviceJogWheelZone0", "ActionType": "disabled"},
            {"MouseButton": "DeviceJogWheelZone1", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 0, "StartDelay": -1, "Toggle": true},
            {"MouseButton": "DeviceJogWheelZone2", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 100, "StartDelay": 0},
            {"MouseButton": "DeviceJogWheelZone3", "ActionType": "scroll_right", "Comment": "Pan", "UseShift": true},
            {"MouseButton": "DeviceJogWheelZone4", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0, "Toggle": false}
        ]
    }]
}
"""#.utf8)
let v5WheelImport = try LegacyV5.decode(v5WheelDocument)
let wheelBindings = v5WheelImport.settings.bindings(for: .express, profileID: nil)
expect(v5WheelImport.omitted == 0, "Read native v5 scroll and inheritance without omissions")
expect(wheelBindings[.shuttle(-1)].usesSmoothShuttleScroll, "Read untimed v5 scroll zones as a scroll wheel")
expect(wheelBindings[.shuttle(-2)] == wheelBindings[.shuttle(-1)], "Inherit v5 wheel mode from the lower detent")
expect(wheelBindings[.jog(-1)].kind == .scroll && !wheelBindings[.jog(-1)].usesSmoothShuttleScroll,
       "Wheel decoding does not make jog actions continuous")
expect(!wheelBindings[.shuttle(0)].isAssigned, "Keep an explicitly disabled center")
expect(!wheelBindings[.shuttle(1)].repeatsWhileHeld, "Preserve a once-only v5 scroll mapping")
expect(wheelBindings[.shuttle(4)].usesSmoothShuttleScroll, "The v5 context flag does not control scroll timing")
expect(wheelBindings[.shuttle(2)].repeatIntervalMilliseconds == 100 && !wheelBindings[.shuttle(2)].usesSmoothShuttleScroll,
       "Preserve an explicitly timed v5 scroll mapping")
expect(wheelBindings[.shuttle(3)].usesSmoothShuttleScroll && wheelBindings[.shuttle(3)].scrollDirection == .right &&
       wheelBindings[.shuttle(3)].modifierFlags == shift && wheelBindings[.shuttle(3)].note == "Pan",
       "Preserve wheel axis, modifiers, and description")
let exportedMixedV5 = try roundTrip(v5WheelImport.settings, format: .v5).settings.bindings(for: .express, profileID: nil)
expect(exportedMixedV5[.shuttle(3)] == wheelBindings[.shuttle(3)], "Keep configurable v5 wheel settings on export")
expect(!exportedMixedV5[.shuttle(1)].repeatsWhileHeld && exportedMixedV5[.shuttle(4)].usesSmoothShuttleScroll,
       "Keep v5 one-shot scroll mappings separate from the wheel on export")

func testSettingsHistory() throws {
    let history = SettingsHistory()
    var imported = v5WheelImport.settings
    imported.profiles = [premiere]
    imported.macros = [macro]
    var settings = imported
    history.record("Import Settings", from: MappingSettings(), to: imported) { settings = $0 }
    try history.undo()
    expect(settings == MappingSettings(), "Undo restores defaults, profiles, and macros together")
    try history.redo()
    expect(settings == imported, "Redo restores an entire import")

    var text = ""
    func recordText(_ value: String) {
        history.record("Edit Text", from: text, to: value, coalescingKey: "Text") { text = $0 }
        text = value
    }
    recordText("a")
    recordText("ab")
    history.finishCoalescing()
    recordText("abc")
    try history.undo()
    expect(text == "ab", "Undo reverts only the current text editing session")
    try history.undo()
    expect(text.isEmpty, "Undo coalesces consecutive typing")
    try history.redo()
    expect(text == "ab", "Redo replays the full text editing session")
    recordText("alternate")
    expect(history.redoName == nil, "A new edit invalidates the redo branch")

    var editNumber = 0
    for number in 1...101 {
        history.record("Change Mapping", from: editNumber, to: number) { editNumber = $0 }
        editNumber = number
    }
    for number in (1...100).reversed() {
        try history.undo()
        expect(editNumber == number, "Undo preserves order through the latest 100 changes")
    }
    expect(history.undoName == nil, "The oldest change rotates out of memory")
    for number in 2...101 {
        try history.redo()
        expect(editNumber == number, "Redo restores changes in order")
    }
    expect(history.redoName == nil, "Redo drains the available changes")

    enum RegistrationError: Error { case shortcutUnavailable }
    let shortcutHistory = SettingsHistory()
    var canRegister = false
    var shortcut = Shortcut.arrow(1)
    shortcutHistory.record("Change Settings Shortcut", from: .arrow(-1), to: shortcut) {
        guard canRegister else { throw RegistrationError.shortcutUnavailable }
        shortcut = $0
    }
    do {
        try shortcutHistory.undo()
        preconditionFailure("A failed shortcut registration should be reported")
    } catch RegistrationError.shortcutUnavailable {
        expect(shortcut == .arrow(1) && shortcutHistory.undoName != nil && shortcutHistory.redoName == nil,
               "A failed undo leaves the change available to retry")
    }
    canRegister = true
    try shortcutHistory.undo()
    expect(shortcut == .arrow(-1), "Undo succeeds when registration is available again")
}

try testSettingsHistory()

let fixturePaths = Array(CommandLine.arguments.dropFirst())
if !fixturePaths.isEmpty {
    expect((3...5).contains(fixturePaths.count),
           "Pass After Effects v4, Premiere v4 and full v5 export, then optionally default v4 and factory v5 files")
    let fixtures = try fixturePaths.prefix(3).map { path in
        let url = URL(fileURLWithPath: path)
        return try SettingsFormat(url: url).decode(Data(contentsOf: url))
    }
    let aeFast = fixtures[0]
    let aeExpress = aeFast.settings.bindings(for: .express, profileID: afterEffectsID)[.shuttle(7)]
    expect(aeExpress.shortcut?.keyCode == 124, "After Effects v4 fast Xpress right shuttle")
    expect(aeExpress.shortcut?.modifiers == CGEventFlags([.maskCommand, .maskShift]).rawValue, "After Effects v4 modifiers")
    expect(aeExpress.repeatIntervalMilliseconds == 33, "After Effects v4 fast timing")

    for (index, result) in fixtures.dropFirst().enumerated() {
        let models: [ShuttleModel] = index == 0 ? [.express, .proV1, .proV2] : [.express, .proV2]
        for model in models {
            let bindings = result.settings.bindings(for: model, profileID: premiereID)
            expect(bindings[negativeReturn].shortcut?.keyCode == 40, "Premiere K on negative return")
            expect(bindings[positiveReturn].shortcut?.keyCode == 40, "Premiere K on positive return")
            expect(bindings[.shuttleTransition(from: 0, to: 1)].shortcut?.keyCode == 37, "Premiere L turning right")
            expect(bindings[.shuttleTransition(from: 0, to: -1)].shortcut?.keyCode == 38, "Premiere J turning left")
        }
    }
    let v5 = fixtures[2]
    let v5AE = v5.settings.bindings(for: .proV2, profileID: afterEffectsID)
    expect(Set(v5.settings.profiles.map { $0.bundleID.lowercased() }).count == 67,
           "Import all distinct v5 bundle identifiers")
    expect(v5.settings.profiles.count == 73, "Retain alternate v5 profiles")
    expect(v5.settings.macros?.count == 20, "Import all 20 supplied vendor macros")
    let global = v5.settings.bindings(for: .proV2, profileID: nil)
    expect(global[.button(1)].applicationURL?.lastPathComponent == "Safari.app", "Import vendor .app launch")
    expect(global[.button(10)].systemAction == .volumeDown, "Import vendor volume control")
    expect(global[.button(13)].systemAction == .brightnessUp, "Import vendor brightness control")
    expect(fixtures[1].settings.bindings(for: .proV2, profileID: premiereID)[.button(13)].kind == .switchProfile,
           "Import v4 Premiere profile switch")
    expect(v5AE[.button(1)].holdsShortcut, "Retain custom AE Pro v2 held key")
    expect(v5AE[.shuttle(7)].repeatIntervalMilliseconds == 100, "Convert v5 repeat rate to interval")
    expect(!global[.shuttle(1)].isAssigned && !global[.shuttle(-7)].isAssigned, "Keep explicitly disabled v5 fallback zones")
    expectScrollWheel(v5.settings, profileID: "com.google.Chrome")
    let restored = try roundTrip(v5.settings, format: .v5)
    expect(restored.settings.profiles.count == v5.settings.profiles.count, "Full v5 export round-trips profiles")
    let savedV5AE = restored.settings.bindings(for: .proV2, profileID: afterEffectsID)
    expect(savedV5AE[.shuttle(7)] == v5AE[.shuttle(7)], "Round-trip v5 repeat timing and source values")
    print("All three supplied Contour settings files passed")

    if fixturePaths.count >= 4 {
        let defaults = try LegacyV4.decode(Data(contentsOf: URL(fileURLWithPath: fixturePaths[3])))
        expectScrollWheel(defaults.settings)
        print("Vendor v4 default scroll wheel settings passed")
    }
    if fixturePaths.count >= 5 {
        let factory = try LegacyV5.decode(Data(contentsOf: URL(fileURLWithPath: fixturePaths[4])))
        expectScrollWheel(factory.settings, profileID: "com.google.Chrome")
        expectScrollWheel(factory.settings)
        print("Vendor v5 factory scroll wheel settings passed")
    }
}
print("Settings transfer tests passed")

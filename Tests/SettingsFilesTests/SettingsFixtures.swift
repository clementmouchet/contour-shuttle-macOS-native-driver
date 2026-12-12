import CoreGraphics

func roundTrip(_ settings: MappingSettings, format: SettingsFormat) throws -> LegacyImport {
    let encoded = try format.encode(settings)
    return try format.decode(encoded.data)
}

let premiereID = "com.adobe.PremierePro.26"
let afterEffectsID = "com.adobe.AfterEffects.application"
let negativeReturn = ShuttleControl.shuttleTransition(from: -1, to: 0)
let positiveReturn = ShuttleControl.shuttleTransition(from: 1, to: 0)

let pro: DeviceBindings = {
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
    return pro
}()

let premiere = AppProfile(id: premiereID, name: "Premiere", devices: [ShuttleModel.proV2.rawValue: pro])
let profileOnly = MappingSettings(profiles: [premiere])

let shift = CGEventFlags.maskShift.rawValue
let option = CGEventFlags.maskAlternate.rawValue
let macro = VendorMacro(id: "test-macro", name: "Cycle Tools", groups: [
    [
        MacroStep(action: BindingAction(kind: .typeText, text: "Tool 🧭")),
        MacroStep(action: BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: 36)), delayMilliseconds: 75),
    ],
    [MacroStep(action: BindingAction(kind: .shortcut, shortcut: .arrow(1)))],
])

let extended: MappingSettings = {
    var actionBindings = DeviceBindings()
    actionBindings[.button(1)] = BindingAction(kind: .openApplication, applicationPath: "/Applications/Test.app")
    actionBindings[.button(2)] = BindingAction(kind: .mouse, mouseAction: .rightClick, modifierFlags: shift)
    actionBindings[.button(3)] = BindingAction(kind: .system, systemAction: .volumeDown)
    actionBindings[.button(4)] = BindingAction(kind: .typeText, text: "Line 1\nLine 2")
    actionBindings[.button(5)] = BindingAction(kind: .modifier, modifierFlags: option)
    actionBindings[.button(6)] = BindingAction(kind: .switchProfile)
    actionBindings[.button(7)] = BindingAction(kind: .macro, macroID: macro.id)
    return MappingSettings(profiles: [
        AppProfile(id: premiereID, name: "Premiere", devices: [ShuttleModel.proV2.rawValue: actionBindings]),
        AppProfile(id: "alt", name: "Premiere Edit", devices: [ShuttleModel.proV2.rawValue: pro], targetBundleID: premiereID),
    ], macros: [macro])
}()

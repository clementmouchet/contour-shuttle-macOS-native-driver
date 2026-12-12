import AppKit
import Carbon.HIToolbox
import Foundation

func testStockPreset() throws {
    let stockArchive = try UlanziPresetArchive.read(stockPresetURL)
    let stock = try UlanziStudioPreset.decode(profileManifest: stockArchive.profileManifest,
                                             pageManifest: stockArchive.pageManifest, fallbackName: "Fallback")
    let stockBindings: [StudioControl: BindingAction] = [
        .topLeft: media(.previousTrack), .topMiddle: media(.playPause), .topRight: media(.nextTrack),
        .upperLeft: shortcut(kVK_ANSI_V, "V", .command), .upperRight: shortcut(kVK_ANSI_Z, "Z", [.command, .shift]),
        .lowerLeft: shortcut(kVK_ANSI_C, "C", .command), .lowerRight: shortcut(kVK_ANSI_Z, "Z", .command),
        .dialPress: media(.mute), .counterclockwise: media(.volumeDown), .clockwise: media(.volumeUp),
        .heldCounterclockwise: media(.volumeDown), .heldClockwise: media(.volumeUp)
    ]
    try expect(stock.name == "Default Profile" && stock.applicationBundleID == nil, "The stock Dial profile keeps its own name")
    try expect(stock.bindings == stockBindings, "Every calibrated physical button and dial direction is translated")
    try expect(stock.issues.isEmpty && stock.macros.isEmpty && stock.gestures.isEmpty, "Stock direct actions need no conversion notes")
}

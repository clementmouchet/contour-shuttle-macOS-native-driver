import Foundation

func testUnsupportedDevice(model: String) throws {
    let pageManifest = try UlanziPresetArchive.read(stockPresetURL).pageManifest
    do {
        let other = try json(["Device": ["Model": model]])
        _ = try UlanziStudioPreset.decode(profileManifest: other, pageManifest: pageManifest, fallbackName: "Other Device")
        try fail("A different controller must never use the D100H coordinate map")
    } catch UlanziStudioPreset.Failure.unsupportedDevice(let unsupported) {
        try expect(unsupported == model, "Report the actual unsupported model")
    }
}

func testInvalidPage() throws {
    let profileManifest = try json(["Device": ["Model": "Dial"], "Controllers": [keypad([:])]])
    do {
        _ = try UlanziStudioPreset.decode(profileManifest: profileManifest, pageManifest: Data("[]".utf8), fallbackName: "Invalid Page")
        try fail("Invalid explicit pages must not be replaced by the profile manifest")
    } catch UlanziStudioPreset.Failure.invalidPage {}
}

func testUnsupportedVersion() throws {
    let pageManifest = try UlanziPresetArchive.read(stockPresetURL).pageManifest
    do {
        let laterVersion = try json(["Device": ["Model": "Dial"], "Version": "3.0"])
        _ = try UlanziStudioPreset.decode(profileManifest: laterVersion, pageManifest: pageManifest, fallbackName: "New Version")
        try fail("Unknown manifest versions must not be interpreted with the known schema")
    } catch UlanziStudioPreset.Failure.unsupportedVersion {}
}

import Foundation

private let versionHeader = Data("#Version: 2\n".utf8)

func testArchiveFraming() throws {
    let framed = try UlanziPresetArchive.read(stockPresetURL)
    let bytes = try Data(contentsOf: stockPresetURL)
    try expect(bytes.starts(with: versionHeader), "The stock preset includes the Studio version header")

    try withArchiveDirectory { directory in
        let plainURL = directory.appendingPathComponent("Studio [preset].zip")
        try bytes.dropFirst(versionHeader.count).write(to: plainURL)
        let plain = try UlanziPresetArchive.read(plainURL)

        try expect(plain.profileManifest == framed.profileManifest && plain.pageManifest == framed.pageManifest,
                   "The same manifests are read with or without a Studio version header")
    }
}

func testTruncatedArchive() throws {
    let bytes = try Data(contentsOf: stockPresetURL)
    try withArchiveDirectory { directory in
        let invalidURL = directory.appendingPathComponent("Truncated.ulanziDeckProfile")
        try bytes.prefix(versionHeader.count + 4).write(to: invalidURL)

        do {
            _ = try UlanziPresetArchive.read(invalidURL)
            try fail("Reject a truncated ZIP")
        } catch UlanziPresetArchive.Failure.invalidArchive {}
    }
}

func testMultipageArchive() throws {
    let manifest = Data("{}".utf8)
    try withArchiveDirectory { directory in
        let archive = try makeZIP(in: directory, files: [
            "manifest.json": manifest,
            "Profiles/first/manifest.json": manifest,
            "Profiles/second/manifest.json": manifest,
        ])

        do {
            _ = try UlanziPresetArchive.read(archive)
            try fail("Reject a multipage preset")
        } catch UlanziPresetArchive.Failure.unsupportedLayout {}
    }
}

func testTraversalArchive() throws {
    try withArchiveDirectory { directory in
        let archive = try makeZIP(in: directory, files: ["../manifest.json": Data("{}".utf8)])

        do {
            _ = try UlanziPresetArchive.read(archive)
            try fail("Reject a traversal manifest")
        } catch UlanziPresetArchive.Failure.invalidArchive {}
    }
}

func testOversizedManifest() throws {
    let oversized = Data(repeating: 0x20, count: UlanziPresetArchive.manifestLimit + 1)
    try withArchiveDirectory { directory in
        let archive = try makeZIP(in: directory, files: ["manifest.json": oversized])

        do {
            _ = try UlanziPresetArchive.read(archive)
            try fail("Apply the manifest size limit after decompression")
        } catch UlanziPresetArchive.Failure.tooLarge {}
    }
}

func testArchiveIgnoresFinderMetadata() throws {
    let profile = Data("{\"name\":\"Preset\"}".utf8)
    let page = Data("{\"name\":\"Layout\"}".utf8)
    try withArchiveDirectory { directory in
        let archive = try makeZIP(in: directory, files: [
            "Example.profile/manifest.json": profile,
            "Example.profile/Profiles/first/manifest.json": page,
            "__MACOSX/manifest.json": Data("Finder metadata".utf8),
        ])
        let preset = try UlanziPresetArchive.read(archive)
        try expect(preset.profileManifest == profile && preset.pageManifest == page,
                   "Ignore Finder's metadata directory when locating the project manifests")
    }
}

func testArchiveRejectsMultipleProfiles() throws {
    let manifest = Data("{}".utf8)
    try withArchiveDirectory { directory in
        let archive = try makeZIP(in: directory, files: ["one.profile/manifest.json": manifest, "two.profile/manifest.json": manifest])
        do {
            _ = try UlanziPresetArchive.read(archive)
            try fail("Do not arbitrarily choose a profile from a preset pack")
        } catch UlanziPresetArchive.Failure.unsupportedLayout {}
    }
}

func testArchiveRejectsDirectoryAndUnrelatedZIP() throws {
    try withArchiveDirectory { directory in
        do {
            _ = try UlanziPresetArchive.read(directory)
            try fail("A directory is not a preset archive")
        } catch UlanziPresetArchive.Failure.invalidArchive {}

        let archive = try makeZIP(in: directory, files: ["README.txt": Data("Not a preset".utf8)])
        do {
            _ = try UlanziPresetArchive.read(archive)
            try fail("A ZIP without a preset manifest must be rejected")
        } catch UlanziPresetArchive.Failure.invalidArchive {}
    }
}

private func withArchiveDirectory(_ body: (URL) throws -> Void) throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: directory) }

    try body(directory)
}

private func makeZIP(in directory: URL, files: [String: Data]) throws -> URL {
    let contents = directory.appendingPathComponent("contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: false)
    for (path, data) in files {
        let url = contents.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    let archive = directory.appendingPathComponent("Preset.zip")
    let process = Process()
    process.currentDirectoryURL = contents
    process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    process.arguments = ["-q", archive.path] + files.keys.sorted()
    try process.run()
    process.waitUntilExit()
    try expect(process.terminationStatus == 0, "Create the test ZIP with the requested members")
    return archive
}

import Foundation

private struct InvalidSavedMappings: LocalizedError {
    var errorDescription: String? { "Could not read saved Shuttle OSS mappings." }
}

let tools = PresetTools.make {
    let domain = UserDefaults.standard.persistentDomain(forName: SharedDriverSettings.appIdentifier)
    guard let value = domain?[SharedDriverSettings.mappingsKey] else {
        return MappingSettings()
    }
    guard let data = value as? Data, let mappings = try? JSONDecoder().decode(MappingSettings.self, from: data) else {
        throw InvalidSavedMappings()
    }
    return mappings
}
let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
var server = MCPServer(tools: tools, serverVersion: version)
await server.run()

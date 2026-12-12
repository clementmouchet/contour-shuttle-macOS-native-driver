import Foundation

struct PresetProfileSummary: Codable, Sendable {
    let id: String
    let name: String
    let bundleID: String
    let models: [String]
    let automaticModels: [String]

    private enum CodingKeys: String, CodingKey {
        case id, name, models
        case bundleID = "bundle_id"
        case automaticModels = "automatic_models"
    }
}

enum PresetCatalog {
    static func summaries(in settings: MappingSettings) -> [PresetProfileSummary] {
        settings.profiles.map { profile in
            let models = profile.devices.keys.sorted()
            let automatic = models.filter { id in
                guard let model = ShuttleModel(rawValue: id) else { return false }
                return settings.automaticProfile(for: profile.bundleID, model: model)?.id == profile.id
            }
            return .init(id: profile.id, name: profile.name, bundleID: profile.bundleID, models: models, automaticModels: automatic)
        }
    }
}

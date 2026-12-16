/// A resolution is valid for one settings revision. Keep at most one per model
/// even if the user switches between hundreds of apps or reconnects hardware.
final class RuntimeMappings {
    final class Resolution {
        fileprivate let bundleID: String?
        fileprivate let overrideID: String?
        let profileID: String?
        let profile: AppProfile?
        let bindings: DeviceBindings
        let combinations: [ShuttleCombination: BindingAction]

        fileprivate init(_ settings: MappingSettings, model: ShuttleModel, bundleID: String?, overrideID: String?) {
            self.bundleID = bundleID
            self.overrideID = overrideID
            profileID = overrideID ?? settings.automaticProfile(for: bundleID, model: model)?.id
            // An explicit target may exist only on a different Shuttle model.
            let candidate = settings.profile(withID: profileID)
            profile = candidate?.devices[model.rawValue] == nil ? nil : candidate
            bindings = settings.bindings(for: model, profileID: profileID)
            combinations = settings.activeCombinationActions(for: model, profileID: profileID)
        }
    }

    let settings: MappingSettings
    private var cache: [ShuttleModel: Resolution] = [:]

    init(_ settings: MappingSettings) {
        self.settings = settings
    }

    func resolve(for model: ShuttleModel, bundleID: String?, overrideID: String?) -> Resolution {
        if let current = cache[model], current.bundleID == bundleID, current.overrideID == overrideID {
            return current
        }
        let current = Resolution(settings, model: model, bundleID: bundleID, overrideID: overrideID)
        cache[model] = current
        return current
    }
}

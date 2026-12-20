import Foundation

func storedBool(_ key: String, default defaultValue: Bool) -> Bool {
    UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
}

func storedDouble(_ key: String, default defaultValue: Double) -> Double {
    UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue
}

func storedFanTargets() -> [Int: Double] {
    let values = UserDefaults.standard.dictionary(forKey: "FanTargets") as? [String: Double] ?? [:]
    return Dictionary(uniqueKeysWithValues: values.compactMap { key, value in Int(key).map { ($0, value) } })
}

func storedFanModes() -> [Int: Bool] {
    let values = UserDefaults.standard.dictionary(forKey: "FanManualModes") as? [String: Bool] ?? [:]
    return Dictionary(uniqueKeysWithValues: values.compactMap { key, value in Int(key).map { ($0, value) } })
}

func storedDisabledFeatures(from defaults: UserDefaults = .standard) -> Set<Feature> {
    if let values = defaults.stringArray(forKey: "DisabledFeatures") {
        return Set(values.compactMap(Feature.init(rawValue:)).filter(\.canDisable))
    }
    return defaults.object(forKey: "DisplayFeatureEnabled") as? Bool == false ? [.display] : []
}

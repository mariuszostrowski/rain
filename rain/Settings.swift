//
//  Settings.swift
//  rain
//
//  What is behind the glass. Stored in the screen saver's own defaults domain
//  and edited from the Options sheet in System Settings.
//

import ScreenSaver

enum SceneKind: Int, CaseIterable {
    case street = 0
    case trees = 1

    var title: String {
        switch self {
        case .street: return "City street at night"
        case .trees:  return "Trees in the breeze"
        }
    }
}

enum Season: Int, CaseIterable {
    case summer = 0
    case autumn = 1

    var title: String {
        switch self {
        case .summer: return "Summer"
        case .autumn: return "Autumn"
        }
    }
}

struct RainSettings: Equatable {
    var scene: SceneKind = .street
    var season: Season = .summer

    private static let sceneKey = "scene"
    private static let seasonKey = "season"

    private static var defaults: UserDefaults? {
        let module = Bundle(for: RainView.self).bundleIdentifier ?? "com.mariuszostrowski.Rain.screensaver"
        return ScreenSaverDefaults(forModuleWithName: module)
    }

    /// Missing or unknown values fall back to the original night street.
    static func load() -> RainSettings {
        guard let defaults else { return RainSettings() }
        return RainSettings(scene: SceneKind(rawValue: defaults.integer(forKey: sceneKey)) ?? .street,
                            season: Season(rawValue: defaults.integer(forKey: seasonKey)) ?? .summer)
    }

    func save() {
        guard let defaults = Self.defaults else { return }
        defaults.set(scene.rawValue, forKey: Self.sceneKey)
        defaults.set(season.rawValue, forKey: Self.seasonKey)
        defaults.synchronize()
    }
}

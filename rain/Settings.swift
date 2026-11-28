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

/// Lighting of the trees scene, relative to its built-in look. There is no interface for
/// these: tools/preview.sh sets them so that the balance can be tuned by eye.
struct Tuning: Equatable {
    var ambient: Float = 1      // daylight left in the sky
    var nearLight: Float = 0    // light spilling out of the window onto what is close; off by default
    var lamps: Float = 1        // the lamps further back
    var seed: UInt64 = 0        // non-zero: grow the same scene every time
}

struct RainSettings: Equatable {
    var scene: SceneKind = .street
    var season: Season = .summer
    var tuning = Tuning()

    private static let sceneKey = "scene"
    private static let seasonKey = "season"

    private static var defaults: UserDefaults? {
        let module = Bundle(for: RainView.self).bundleIdentifier ?? "com.mariuszostrowski.Rain.screensaver"
        return ScreenSaverDefaults(forModuleWithName: module)
    }

    /// Missing or unknown values fall back to the original night street.
    static func load() -> RainSettings {
        guard let defaults else { return RainSettings() }
        func factor(_ key: String, _ standard: Float) -> Float {
            (defaults.object(forKey: key) as? NSNumber)?.floatValue ?? standard
        }
        let tuning = Tuning(ambient: factor("tuneAmbient", 1), nearLight: factor("tuneNearLight", 0),
                            lamps: factor("tuneLamps", 1),
                            seed: UInt64(bitPattern: Int64(defaults.integer(forKey: "tuneSeed"))))
        return RainSettings(scene: SceneKind(rawValue: defaults.integer(forKey: sceneKey)) ?? .street,
                            season: Season(rawValue: defaults.integer(forKey: seasonKey)) ?? .summer,
                            tuning: tuning)
    }

    func save() {
        guard let defaults = Self.defaults else { return }
        defaults.set(scene.rawValue, forKey: Self.sceneKey)
        defaults.set(season.rawValue, forKey: Self.seasonKey)
        defaults.synchronize()
    }
}

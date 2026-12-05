//
//  Settings.swift
//  rain
//
//  The Trees scene's own settings. Stored in the screen saver's defaults domain
//  like the options in RainOptions.swift, and edited from the same Options sheet.
//

import ScreenSaver

enum Season: Int, CaseIterable {
    case summer = 0
    case autumn = 1

    var title: String {
        switch self {
        case .summer: return RainStrings.summer
        case .autumn: return RainStrings.autumn
        }
    }
}

struct RainSettings: Equatable {
    var season: Season = .summer

    // 1 is the standard look for each
    var daylight: Float = 1         // light left in the sky
    var lamps: Float = 1            // the lamps among the trees
    var windowLight: Float = 0      // light from the window falling on what is close; normally off
    var density: Float = 1          // how many trees there are

    /// Non-zero grows the same scene every time. Set by tools/preview.sh so that settings
    /// can be compared on one scene; never saved from here.
    var seed: UInt64 = 0

    static let daylightRange: ClosedRange<Float> = 0.4...2.0
    static let lampsRange: ClosedRange<Float> = 0.0...2.0
    static let windowLightRange: ClosedRange<Float> = 0.0...3.0
    static let densityRange: ClosedRange<Float> = 0.5...2.0

    private static let seasonKey = "season"
    private static let daylightKey = "daylight"
    private static let lampsKey = "lamps"
    private static let windowLightKey = "windowLight"
    private static let densityKey = "density"
    private static let seedKey = "previewSeed"

    private static var defaults: UserDefaults? {
        let module = Bundle(for: RainView.self).bundleIdentifier ?? "com.mariuszostrowski.Rain.screensaver"
        return ScreenSaverDefaults(forModuleWithName: module)
    }

    /// Missing or unknown values fall back to the standard trees in summer.
    static func load() -> RainSettings {
        guard let defaults else { return RainSettings() }
        let standard = RainSettings()
        func value(_ key: String, _ fallback: Float, _ range: ClosedRange<Float>) -> Float {
            let stored = (defaults.object(forKey: key) as? NSNumber)?.floatValue ?? fallback
            return min(max(stored, range.lowerBound), range.upperBound)
        }
        return RainSettings(season: Season(rawValue: defaults.integer(forKey: seasonKey)) ?? .summer,
                            daylight: value(daylightKey, standard.daylight, daylightRange),
                            lamps: value(lampsKey, standard.lamps, lampsRange),
                            windowLight: value(windowLightKey, standard.windowLight, windowLightRange),
                            density: value(densityKey, standard.density, densityRange),
                            seed: UInt64(bitPattern: Int64(defaults.integer(forKey: seedKey))))
    }

    func save() {
        guard let defaults = Self.defaults else { return }
        defaults.set(season.rawValue, forKey: Self.seasonKey)
        defaults.set(daylight, forKey: Self.daylightKey)
        defaults.set(lamps, forKey: Self.lampsKey)
        defaults.set(windowLight, forKey: Self.windowLightKey)
        defaults.set(density, forKey: Self.densityKey)
        defaults.synchronize()
    }
}

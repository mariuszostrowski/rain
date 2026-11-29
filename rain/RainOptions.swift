//
//  RainOptions.swift
//  rain
//
//  User options (stored with ScreenSaverDefaults) and the Options sheet.
//
//  Strings are translated in code rather than in a string catalog: the saver
//  runs inside Apple's legacyScreenSaver host, and a built-in table is the most
//  dependable way to follow the user's language there.
//

import AppKit
import ScreenSaver

enum RainOptions {
    private static let showClockKey = "ShowClock"

    private static var defaults: ScreenSaverDefaults? {
        let id = Bundle(for: RainView.self).bundleIdentifier ?? "Rain"
        let d = ScreenSaverDefaults(forModuleWithName: id)
        d?.register(defaults: [showClockKey: false])
        return d
    }

    static var showClock: Bool {
        get { defaults?.bool(forKey: showClockKey) ?? false }
        set {
            guard let d = defaults else { return }
            d.set(newValue, forKey: showClockKey)
            d.synchronize()
        }
    }
}

// MARK: - Localisation

enum RainStrings {
    /// [language: (show clock, done)] — every language macOS can be set to.
    private static let table: [String: (String, String)] = [
        "en": ("Show clock", "Done"),
        "ar": ("إظهار الساعة", "تم"),
        "bg": ("Показвай часовник", "Готово"),
        "bn": ("ঘড়ি দেখান", "সম্পন্ন"),
        "ca": ("Mostra el rellotge", "Fet"),
        "cs": ("Zobrazovat hodiny", "Hotovo"),
        "da": ("Vis ur", "Færdig"),
        "de": ("Uhr anzeigen", "Fertig"),
        "el": ("Εμφάνιση ρολογιού", "Τέλος"),
        "es": ("Mostrar reloj", "OK"),
        "et": ("Kuva kell", "Valmis"),
        "fi": ("Näytä kello", "Valmis"),
        "fr": ("Afficher l’horloge", "OK"),
        "gu": ("ઘડિયાળ બતાવો", "થઈ ગયું"),
        "he": ("הצגת שעון", "סיום"),
        "hi": ("घड़ी दिखाएँ", "पूर्ण"),
        "hr": ("Prikaži sat", "Gotovo"),
        "hu": ("Óra megjelenítése", "Kész"),
        "id": ("Tampilkan jam", "Selesai"),
        "it": ("Mostra orologio", "Fine"),
        "ja": ("時計を表示", "完了"),
        "kk": ("Сағатты көрсету", "Дайын"),
        "kn": ("ಗಡಿಯಾರ ತೋರಿಸಿ", "ಮುಗಿದಿದೆ"),
        "ko": ("시계 표시", "완료"),
        "lt": ("Rodyti laikrodį", "Atlikta"),
        "lv": ("Rādīt pulksteni", "Gatavs"),
        "ml": ("ക്ലോക്ക് കാണിക്കുക", "പൂർത്തിയായി"),
        "mr": ("घड्याळ दाखवा", "पूर्ण झाले"),
        "ms": ("Tunjukkan jam", "Selesai"),
        "nb": ("Vis klokke", "Ferdig"),
        "nl": ("Toon klok", "Gereed"),
        "or": ("ଘଣ୍ଟା ଦେଖାନ୍ତୁ", "ହୋଇଗଲା"),
        "pa": ("ਘੜੀ ਦਿਖਾਓ", "ਹੋ ਗਿਆ"),
        "pl": ("Wyświetlaj zegar", "Gotowe"),
        "pt": ("Mostrar relógio", "OK"),
        "ro": ("Afișează ceasul", "Gata"),
        "ru": ("Показывать часы", "Готово"),
        "sk": ("Zobrazovať hodiny", "Hotovo"),
        "sl": ("Prikaži uro", "Končano"),
        "sr": ("Прикажи сат", "Готово"),
        "sv": ("Visa klocka", "Klar"),
        "ta": ("கடிகாரத்தைக் காட்டு", "முடிந்தது"),
        "te": ("గడియారం చూపించు", "పూర్తయింది"),
        "th": ("แสดงนาฬิกา", "เสร็จสิ้น"),
        "tr": ("Saati göster", "Bitti"),
        "uk": ("Показувати годинник", "Готово"),
        "ur": ("گھڑی دکھائیں", "ہو گیا"),
        "vi": ("Hiển thị đồng hồ", "Xong"),
        "zh-Hans": ("显示时钟", "完成"),
        "zh-Hant": ("顯示時鐘", "完成"),
    ]

    private static var entry: (String, String) {
        for id in Locale.preferredLanguages {
            let locale = Locale(identifier: id)
            let language = locale.language.languageCode?.identifier ?? id
            if language == "zh" {
                let script = locale.language.script?.identifier
                let region = locale.region?.identifier
                let traditional = script == "Hant" || (script == nil && ["TW", "HK", "MO"].contains(region ?? ""))
                return table[traditional ? "zh-Hant" : "zh-Hans"]!
            }
            if language == "no" || language == "nn" { return table["nb"]! }
            if let e = table[language] { return e }
        }
        return table["en"]!
    }

    static var showClock: String { entry.0 }
    static var done: String { entry.1 }
}

// MARK: - Options sheet

final class RainOptionsSheet: NSObject {

    let window: NSWindow
    private let toggle = NSSwitch()
    private let scenePopUp = NSPopUpButton()
    private let seasonPopUp = NSPopUpButton()
    private let daylight = RainOptionsSheet.slider(RainSettings.daylightRange)
    private let lamps = RainOptionsSheet.slider(RainSettings.lampsRange)
    private let windowLight = RainOptionsSheet.slider(RainSettings.windowLightRange)
    private let density = RainOptionsSheet.slider(RainSettings.densityRange)
    private let restore = NSButton()
    private let onChange: (Bool) -> Void
    private let onSceneChange: () -> Void

    /// A slider that reports once, when it is let go: every change regrows the scene.
    private static func slider(_ range: ClosedRange<Float>) -> NSSlider {
        let slider = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound), target: nil, action: nil)
        slider.isContinuous = false
        return slider
    }

    /// `onChange` reports the clock switch; `onSceneChange` runs after the scene
    /// behind the glass or one of its settings has been changed and saved.
    init(onChange: @escaping (Bool) -> Void, onSceneChange: @escaping () -> Void) {
        self.onChange = onChange
        self.onSceneChange = onSceneChange
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 120),
                          styleMask: [.titled], backing: .buffered, defer: true)
        super.init()

        let label = NSTextField(labelWithString: RainStrings.showClock)
        toggle.state = RainOptions.showClock ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggled(_:))

        let row = NSStackView(views: [label, NSView(), toggle])
        row.orientation = .horizontal
        row.distribution = .fill
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        // The scene behind the glass. These labels are not translated yet.
        scenePopUp.addItems(withTitles: SceneKind.allCases.map(\.title))
        seasonPopUp.addItems(withTitles: Season.allCases.map(\.title))
        for control in [scenePopUp, seasonPopUp, daylight, lamps, windowLight, density] as [NSControl] {
            control.target = self
            control.action = #selector(sceneChanged(_:))
        }
        func titled(_ title: String, _ control: NSView) -> [NSView] {
            [NSTextField(labelWithString: title), control]
        }
        let grid = NSGridView(views: [
            titled("Scene:", scenePopUp),
            titled("Season:", seasonPopUp),
            titled("Daylight:", daylight),
            titled("Lamps:", lamps),
            titled("Window light:", windowLight),
            titled("Trees:", density)
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.row(at: 2).topPadding = 8      // the sliders belong to the trees

        restore.title = "Restore Defaults"
        restore.bezelStyle = .push
        restore.target = self
        restore.action = #selector(restoreDefaults(_:))

        let done = NSButton(title: RainStrings.done, target: self, action: #selector(close(_:)))
        done.bezelStyle = .push
        done.keyEquivalent = "\r"
        let buttons = NSStackView(views: [restore, NSView(), done])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [row, grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [row, grid, buttons] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(greaterThanOrEqualToConstant: 340),
            scenePopUp.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
        ])
        window.contentView = content
        show(RainSettings.load())
        window.setContentSize(content.fittingSize)
    }

    private func show(_ settings: RainSettings) {
        scenePopUp.selectItem(at: settings.scene.rawValue)
        seasonPopUp.selectItem(at: settings.season.rawValue)
        daylight.floatValue = settings.daylight
        lamps.floatValue = settings.lamps
        windowLight.floatValue = settings.windowLight
        density.floatValue = settings.density
        // everything but the scene itself only applies to the trees
        for control in [seasonPopUp, daylight, lamps, windowLight, density, restore] as [NSControl] {
            control.isEnabled = settings.scene == .trees
        }
    }

    /// Saves what the controls show and lets the running views regrow their scene.
    private func apply(_ settings: RainSettings) {
        show(settings)
        guard settings != RainSettings.load() else { return }
        settings.save()
        onSceneChange()
    }

    @objc private func toggled(_ sender: NSSwitch) {
        let on = sender.state == .on
        RainOptions.showClock = on
        onChange(on)
    }

    @objc private func sceneChanged(_ sender: Any?) {
        var settings = RainSettings.load()
        settings.scene = SceneKind(rawValue: scenePopUp.indexOfSelectedItem) ?? .street
        settings.season = Season(rawValue: seasonPopUp.indexOfSelectedItem) ?? .summer
        settings.daylight = daylight.floatValue
        settings.lamps = lamps.floatValue
        settings.windowLight = windowLight.floatValue
        settings.density = density.floatValue
        apply(settings)
    }

    /// Puts the sliders back; scene and season stay as chosen.
    @objc private func restoreDefaults(_ sender: Any?) {
        let stored = RainSettings.load()
        var settings = RainSettings()
        settings.scene = stored.scene
        settings.season = stored.season
        settings.seed = stored.seed
        apply(settings)
    }

    @objc private func close(_ sender: Any?) {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.close()
        }
    }
}

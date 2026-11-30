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
    private static let sceneKey = "Scene"

    private static var defaults: ScreenSaverDefaults? {
        let id = Bundle(for: RainView.self).bundleIdentifier ?? "Rain"
        let d = ScreenSaverDefaults(forModuleWithName: id)
        d?.register(defaults: [showClockKey: false, sceneKey: RainScene.street.rawValue])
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

    static var scene: RainScene {
        get { RainScene(rawValue: defaults?.string(forKey: sceneKey) ?? "") ?? .street }
        set {
            guard let d = defaults else { return }
            d.set(newValue.rawValue, forKey: sceneKey)
            d.synchronize()
        }
    }
}

// MARK: - Localisation

enum RainStrings {
    /// [language: (show clock, done, scene)] — every language macOS can be set to.
    private static let table: [String: (String, String, String)] = [
        "en": ("Show clock", "Done", "Scene"),
        "ar": ("إظهار الساعة", "تم", "المشهد"),
        "bg": ("Показвай часовник", "Готово", "Сцена"),
        "bn": ("ঘড়ি দেখান", "সম্পন্ন", "দৃশ্য"),
        "ca": ("Mostra el rellotge", "Fet", "Escena"),
        "cs": ("Zobrazovat hodiny", "Hotovo", "Scéna"),
        "da": ("Vis ur", "Færdig", "Scene"),
        "de": ("Uhr anzeigen", "Fertig", "Szene"),
        "el": ("Εμφάνιση ρολογιού", "Τέλος", "Σκηνή"),
        "es": ("Mostrar reloj", "OK", "Escena"),
        "et": ("Kuva kell", "Valmis", "Stseen"),
        "fi": ("Näytä kello", "Valmis", "Näkymä"),
        "fr": ("Afficher l’horloge", "OK", "Scène"),
        "gu": ("ઘડિયાળ બતાવો", "થઈ ગયું", "દૃશ્ય"),
        "he": ("הצגת שעון", "סיום", "סצנה"),
        "hi": ("घड़ी दिखाएँ", "पूर्ण", "दृश्य"),
        "hr": ("Prikaži sat", "Gotovo", "Scena"),
        "hu": ("Óra megjelenítése", "Kész", "Jelenet"),
        "id": ("Tampilkan jam", "Selesai", "Adegan"),
        "it": ("Mostra orologio", "Fine", "Scena"),
        "ja": ("時計を表示", "完了", "シーン"),
        "kk": ("Сағатты көрсету", "Дайын", "Көрініс"),
        "kn": ("ಗಡಿಯಾರ ತೋರಿಸಿ", "ಮುಗಿದಿದೆ", "ದೃಶ್ಯ"),
        "ko": ("시계 표시", "완료", "장면"),
        "lt": ("Rodyti laikrodį", "Atlikta", "Scena"),
        "lv": ("Rādīt pulksteni", "Gatavs", "Aina"),
        "ml": ("ക്ലോക്ക് കാണിക്കുക", "പൂർത്തിയായി", "ദൃശ്യം"),
        "mr": ("घड्याळ दाखवा", "पूर्ण झाले", "दृश्य"),
        "ms": ("Tunjukkan jam", "Selesai", "Adegan"),
        "nb": ("Vis klokke", "Ferdig", "Scene"),
        "nl": ("Toon klok", "Gereed", "Scène"),
        "or": ("ଘଣ୍ଟା ଦେଖାନ୍ତୁ", "ହୋଇଗଲା", "ଦୃଶ୍ୟ"),
        "pa": ("ਘੜੀ ਦਿਖਾਓ", "ਹੋ ਗਿਆ", "ਦ੍ਰਿਸ਼"),
        "pl": ("Wyświetlaj zegar", "Gotowe", "Scena"),
        "pt": ("Mostrar relógio", "OK", "Cena"),
        "ro": ("Afișează ceasul", "Gata", "Scenă"),
        "ru": ("Показывать часы", "Готово", "Сцена"),
        "sk": ("Zobrazovať hodiny", "Hotovo", "Scéna"),
        "sl": ("Prikaži uro", "Končano", "Prizor"),
        "sr": ("Прикажи сат", "Готово", "Сцена"),
        "sv": ("Visa klocka", "Klar", "Scen"),
        "ta": ("கடிகாரத்தைக் காட்டு", "முடிந்தது", "காட்சி"),
        "te": ("గడియారం చూపించు", "పూర్తయింది", "దృశ్యం"),
        "th": ("แสดงนาฬิกา", "เสร็จสิ้น", "ฉาก"),
        "tr": ("Saati göster", "Bitti", "Sahne"),
        "uk": ("Показувати годинник", "Готово", "Сцена"),
        "ur": ("گھڑی دکھائیں", "ہو گیا", "منظر"),
        "vi": ("Hiển thị đồng hồ", "Xong", "Cảnh"),
        "zh-Hans": ("显示时钟", "完成", "场景"),
        "zh-Hant": ("顯示時鐘", "完成", "場景"),
    ]

    /// The controls of the Trees scene, in the same languages: season, summer, autumn,
    /// daylight, lamps, window light, trees, restore defaults.
    private static let treesTable: [String: [String]] = [
        "en": ["Season", "Summer", "Autumn", "Daylight", "Lamps", "Window light", "Trees", "Restore Defaults"],
        "ar": ["الفصل", "الصيف", "الخريف", "ضوء النهار", "المصابيح", "ضوء النافذة", "الأشجار", "استعادة الإعدادات الافتراضية"],
        "bg": ["Сезон", "Лято", "Есен", "Дневна светлина", "Лампи", "Светлина от прозореца", "Дървета", "Възстанови стандартните"],
        "bn": ["ঋতু", "গ্রীষ্ম", "শরৎ", "দিনের আলো", "বাতি", "জানালার আলো", "গাছ", "ডিফল্ট পুনরুদ্ধার করুন"],
        "ca": ["Estació", "Estiu", "Tardor", "Llum de dia", "Fanals", "Llum de la finestra", "Arbres", "Restaura els valors per defecte"],
        "cs": ["Roční období", "Léto", "Podzim", "Denní světlo", "Lampy", "Světlo z okna", "Stromy", "Obnovit výchozí"],
        "da": ["Årstid", "Sommer", "Efterår", "Dagslys", "Lamper", "Lys fra vinduet", "Træer", "Gendan standarder"],
        "de": ["Jahreszeit", "Sommer", "Herbst", "Tageslicht", "Laternen", "Fensterlicht", "Bäume", "Standard wiederherstellen"],
        "el": ["Εποχή", "Καλοκαίρι", "Φθινόπωρο", "Φως ημέρας", "Φανάρια", "Φως παραθύρου", "Δέντρα", "Επαναφορά προεπιλογών"],
        "es": ["Estación", "Verano", "Otoño", "Luz del día", "Farolas", "Luz de la ventana", "Árboles", "Restaurar valores por omisión"],
        "et": ["Aastaaeg", "Suvi", "Sügis", "Päevavalgus", "Lambid", "Aknavalgus", "Puud", "Taasta vaikeväärtused"],
        "fi": ["Vuodenaika", "Kesä", "Syksy", "Päivänvalo", "Lamput", "Ikkunan valo", "Puut", "Palauta oletukset"],
        "fr": ["Saison", "Été", "Automne", "Lumière du jour", "Lampadaires", "Lumière de la fenêtre", "Arbres", "Rétablir les réglages par défaut"],
        "gu": ["ઋતુ", "ઉનાળો", "પાનખર", "દિવસનો પ્રકાશ", "દીવા", "બારીનો પ્રકાશ", "વૃક્ષો", "ડિફૉલ્ટ પુનઃસ્થાપિત કરો"],
        "he": ["עונה", "קיץ", "סתיו", "אור יום", "פנסים", "אור מהחלון", "עצים", "שחזור ברירות מחדל"],
        "hi": ["ऋतु", "ग्रीष्म", "शरद", "दिन का उजाला", "लैंप", "खिड़की की रोशनी", "पेड़", "डिफ़ॉल्ट रीस्टोर करें"],
        "hr": ["Godišnje doba", "Ljeto", "Jesen", "Dnevno svjetlo", "Svjetiljke", "Svjetlo s prozora", "Drveće", "Vrati zadano"],
        "hu": ["Évszak", "Nyár", "Ősz", "Nappali fény", "Lámpák", "Ablakfény", "Fák", "Alapértékek visszaállítása"],
        "id": ["Musim", "Musim panas", "Musim gugur", "Cahaya siang", "Lampu", "Cahaya jendela", "Pepohonan", "Pulihkan Default"],
        "it": ["Stagione", "Estate", "Autunno", "Luce del giorno", "Lampioni", "Luce della finestra", "Alberi", "Ripristina default"],
        "ja": ["季節", "夏", "秋", "日の光", "街灯", "窓明かり", "木々", "デフォルトに戻す"],
        "kk": ["Маусым", "Жаз", "Күз", "Күндізгі жарық", "Шамдар", "Терезе жарығы", "Ағаштар", "Әдепкіні қалпына келтіру"],
        "kn": ["ಋತು", "ಬೇಸಿಗೆ", "ಶರತ್ಕಾಲ", "ಹಗಲು ಬೆಳಕು", "ದೀಪಗಳು", "ಕಿಟಕಿಯ ಬೆಳಕು", "ಮರಗಳು", "ಡೀಫಾಲ್ಟ್‌ಗಳನ್ನು ಮರುಸ್ಥಾಪಿಸಿ"],
        "ko": ["계절", "여름", "가을", "일광", "가로등", "창문 불빛", "나무", "기본값으로 복원"],
        "lt": ["Metų laikas", "Vasara", "Ruduo", "Dienos šviesa", "Žibintai", "Lango šviesa", "Medžiai", "Atkurti numatytuosius"],
        "lv": ["Gadalaiks", "Vasara", "Rudens", "Dienasgaisma", "Laternas", "Loga gaisma", "Koki", "Atjaunot noklusējumus"],
        "ml": ["ഋതു", "വേനൽ", "ശരത്കാലം", "പകൽവെളിച്ചം", "വിളക്കുകൾ", "ജനാലവെളിച്ചം", "മരങ്ങൾ", "ഡിഫോൾട്ടുകൾ പുനഃസ്ഥാപിക്കുക"],
        "mr": ["ऋतू", "उन्हाळा", "शरद", "दिवसाचा प्रकाश", "दिवे", "खिडकीचा प्रकाश", "झाडे", "डीफॉल्ट पुनर्संचयित करा"],
        "ms": ["Musim", "Musim panas", "Musim luruh", "Cahaya siang", "Lampu", "Cahaya tingkap", "Pokok", "Pulihkan Lalai"],
        "nb": ["Årstid", "Sommer", "Høst", "Dagslys", "Lykter", "Lys fra vinduet", "Trær", "Gjenopprett standarder"],
        "nl": ["Seizoen", "Zomer", "Herfst", "Daglicht", "Lantaarns", "Licht van het raam", "Bomen", "Herstel standaardwaarden"],
        "or": ["ଋତୁ", "ଗ୍ରୀଷ୍ମ", "ଶରତ", "ଦିନର ଆଲୋକ", "ବତୀ", "ଝରକାର ଆଲୋକ", "ଗଛ", "ଡିଫଲ୍ଟ ପୁନଃସ୍ଥାପନ କରନ୍ତୁ"],
        "pa": ["ਰੁੱਤ", "ਗਰਮੀ", "ਪੱਤਝੜ", "ਦਿਨ ਦੀ ਰੌਸ਼ਨੀ", "ਲੈਂਪ", "ਖਿੜਕੀ ਦੀ ਰੌਸ਼ਨੀ", "ਰੁੱਖ", "ਡਿਫੌਲਟ ਰੀਸਟੋਰ ਕਰੋ"],
        "pl": ["Pora roku", "Lato", "Jesień", "Światło dzienne", "Latarnie", "Światło z okna", "Drzewa", "Przywróć domyślne"],
        "pt": ["Estação", "Verão", "Outono", "Luz do dia", "Lâmpadas", "Luz da janela", "Árvores", "Restaurar padrões"],
        "ro": ["Anotimp", "Vară", "Toamnă", "Lumina zilei", "Felinare", "Lumina ferestrei", "Copaci", "Restaurează valorile implicite"],
        "ru": ["Время года", "Лето", "Осень", "Дневной свет", "Фонари", "Свет из окна", "Деревья", "Восстановить настройки по умолчанию"],
        "sk": ["Ročné obdobie", "Leto", "Jeseň", "Denné svetlo", "Lampy", "Svetlo z okna", "Stromy", "Obnoviť predvolené"],
        "sl": ["Letni čas", "Poletje", "Jesen", "Dnevna svetloba", "Svetilke", "Svetloba z okna", "Drevesa", "Obnovi privzeto"],
        "sr": ["Годишње доба", "Лето", "Јесен", "Дневна светлост", "Светиљке", "Светло са прозора", "Дрвеће", "Врати подразумевано"],
        "sv": ["Årstid", "Sommar", "Höst", "Dagsljus", "Lyktor", "Ljus från fönstret", "Träd", "Återställ förval"],
        "ta": ["பருவம்", "கோடை", "இலையுதிர் காலம்", "பகல் வெளிச்சம்", "விளக்குகள்", "ஜன்னல் வெளிச்சம்", "மரங்கள்", "இயல்புநிலைகளை மீட்டமை"],
        "te": ["ఋతువు", "వేసవి", "శరదృతువు", "పగటి వెలుగు", "దీపాలు", "కిటికీ వెలుగు", "చెట్లు", "డిఫాల్ట్‌లను పునరుద్ధరించు"],
        "th": ["ฤดู", "ฤดูร้อน", "ฤดูใบไม้ร่วง", "แสงกลางวัน", "โคมไฟ", "แสงจากหน้าต่าง", "ต้นไม้", "คืนค่าเริ่มต้น"],
        "tr": ["Mevsim", "Yaz", "Sonbahar", "Gün ışığı", "Lambalar", "Pencere ışığı", "Ağaçlar", "Saptanmışlara Dön"],
        "uk": ["Пора року", "Літо", "Осінь", "Денне світло", "Ліхтарі", "Світло з вікна", "Дерева", "Відновити типові"],
        "ur": ["موسم", "گرما", "خزاں", "دن کی روشنی", "لیمپ", "کھڑکی کی روشنی", "درخت", "ڈیفالٹ بحال کریں"],
        "vi": ["Mùa", "Mùa hè", "Mùa thu", "Ánh sáng ban ngày", "Đèn", "Ánh sáng cửa sổ", "Cây", "Khôi phục mặc định"],
        "zh-Hans": ["季节", "夏季", "秋季", "日光", "路灯", "窗户灯光", "树木", "恢复默认"],
        "zh-Hant": ["季節", "夏季", "秋季", "日光", "路燈", "窗戶燈光", "樹木", "還原預設值"],
    ]

    /// The table key for the user's language.
    private static var language: String {
        for id in Locale.preferredLanguages {
            let locale = Locale(identifier: id)
            let language = locale.language.languageCode?.identifier ?? id
            if language == "zh" {
                let script = locale.language.script?.identifier
                let region = locale.region?.identifier
                let traditional = script == "Hant" || (script == nil && ["TW", "HK", "MO"].contains(region ?? ""))
                return traditional ? "zh-Hant" : "zh-Hans"
            }
            if language == "no" || language == "nn" { return "nb" }
            if table[language] != nil { return language }
        }
        return "en"
    }

    private static var entry: (String, String, String) { table[language]! }
    private static func trees(_ index: Int) -> String { (treesTable[language] ?? treesTable["en"]!)[index] }

    static var showClock: String { entry.0 }
    static var done: String { entry.1 }
    static var scene: String { entry.2 }

    static var season: String { trees(0) }
    static var summer: String { trees(1) }
    static var autumn: String { trees(2) }
    static var daylight: String { trees(3) }
    static var lamps: String { trees(4) }
    static var windowLight: String { trees(5) }
    static var treeCount: String { trees(6) }
    static var restoreDefaults: String { trees(7) }
}

// MARK: - Options sheet

final class RainOptionsSheet: NSObject {

    let window: NSWindow
    private let toggle = NSSwitch()
    private let scenes = NSPopUpButton(frame: .zero, pullsDown: false)
    // the Trees scene's own settings, shown only while it is the chosen scene
    private let seasons = NSPopUpButton(frame: .zero, pullsDown: false)
    private let daylight = RainOptionsSheet.slider(RainSettings.daylightRange)
    private let lamps = RainOptionsSheet.slider(RainSettings.lampsRange)
    private let windowLight = RainOptionsSheet.slider(RainSettings.windowLightRange)
    private let density = RainOptionsSheet.slider(RainSettings.densityRange)
    private var treeRows: [NSView] = []
    var onClockChange: (Bool) -> Void = { _ in }
    /// Also called when a setting of the Trees scene changes: the scene is then rebuilt.
    var onSceneChange: (RainScene) -> Void = { _ in }

    /// A slider that reports once, when it is let go: every change regrows the trees.
    private static func slider(_ range: ClosedRange<Float>) -> NSSlider {
        let slider = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound), target: nil, action: nil)
        slider.isContinuous = false
        slider.widthAnchor.constraint(equalToConstant: 170).isActive = true
        return slider
    }

    private let reusable: Bool

    /// One sheet per process, reused every time System Settings asks for it:
    /// the screen saver host does not cope with a fresh window on each request.
    /// On macOS 27 it is the other way round (see RainView.configureSheet), and there
    /// a sheet is made for one showing: `reusable` false.
    init(reusable: Bool = true) {
        self.reusable = reusable
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 160),
                          styleMask: [.titled], backing: .buffered, defer: !reusable)
        if reusable { window.isReleasedWhenClosed = false }
        super.init()

        scenes.addItems(withTitles: RainScene.allCases.map(\.title))
        scenes.selectItem(at: RainScene.allCases.firstIndex(of: RainOptions.scene) ?? 0)
        scenes.target = self
        scenes.action = #selector(sceneChosen(_:))

        toggle.state = RainOptions.showClock ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggled(_:))

        func row(_ title: String, _ control: NSView) -> NSStackView {
            let label = NSTextField(labelWithString: title)
            label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            let r = NSStackView(views: [label, NSView(), control])
            r.orientation = .horizontal
            r.distribution = .fill
            r.alignment = .centerY
            return r
        }
        let sceneRow = row(RainStrings.scene, scenes)
        let clockRow = row(RainStrings.showClock, toggle)

        seasons.addItems(withTitles: Season.allCases.map(\.title))
        for control in [seasons, daylight, lamps, windowLight, density] as [NSControl] {
            control.target = self
            control.action = #selector(treesChanged(_:))
        }
        let restore = NSButton(title: RainStrings.restoreDefaults, target: self, action: #selector(restoreDefaults(_:)))
        restore.bezelStyle = .push
        let restoreRow = NSStackView(views: [NSView(), restore])
        restoreRow.orientation = .horizontal
        treeRows = [row(RainStrings.season, seasons), row(RainStrings.daylight, daylight),
                    row(RainStrings.lamps, lamps), row(RainStrings.windowLight, windowLight),
                    row(RainStrings.treeCount, density), restoreRow]

        let done = NSButton(title: RainStrings.done, target: self, action: #selector(close(_:)))
        done.bezelStyle = .push
        done.keyEquivalent = "\r"
        let buttons = NSStackView(views: [NSView(), done])
        buttons.orientation = .horizontal

        // header: name and version, the project page, then a hairline above the options
        let version = Bundle(for: RainView.self).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let title = NSTextField(labelWithString: version.isEmpty ? "Rain" : "Rain \(version)")
        title.font = .systemFont(ofSize: 20, weight: .semibold)

        let link = NSButton(title: "", target: self, action: #selector(openProjectPage(_:)))
        link.isBordered = false
        link.attributedTitle = NSAttributedString(string: Self.projectURL.host.map { $0 + Self.projectURL.path } ?? "", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.linkColor,
        ])
        link.toolTip = Self.projectURL.absoluteString

        let separator = NSBox()
        separator.boxType = .separator

        let stack = NSStackView(views: [title, link, separator, sceneRow] + treeRows + [clockRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.setCustomSpacing(2, after: title)
        stack.setCustomSpacing(14, after: link)
        stack.setCustomSpacing(16, after: separator)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [separator, sceneRow, clockRow, buttons] + treeRows {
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
        ])
        window.contentView = content
        refresh()
    }

    /// Fits the window to its rows, keeping its top edge where it is.
    private func resize() {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let size = NSSize(width: max(fitting.width, 340), height: max(fitting.height, 150))
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private static let projectURL = URL(string: "https://github.com/mariuszostrowski/rain")!

    @objc private func openProjectPage(_ sender: Any?) {
        NSWorkspace.shared.open(Self.projectURL)
    }

    /// Shows the stored settings (they may have changed since the sheet was last open).
    func refresh() {
        toggle.state = RainOptions.showClock ? .on : .off
        scenes.selectItem(at: RainScene.allCases.firstIndex(of: RainOptions.scene) ?? 0)
        showTrees(RainSettings.load())
    }

    private func showTrees(_ settings: RainSettings) {
        seasons.selectItem(at: settings.season.rawValue)
        daylight.floatValue = settings.daylight
        lamps.floatValue = settings.lamps
        windowLight.floatValue = settings.windowLight
        density.floatValue = settings.density
        let hidden = RainOptions.scene != .trees
        if treeRows.first?.isHidden != hidden || !window.isVisible {
            for row in treeRows { row.isHidden = hidden }
            resize()
        }
    }

    /// Saves the Trees settings and has the running views regrow their scene.
    private func apply(_ settings: RainSettings) {
        showTrees(settings)
        guard settings != RainSettings.load() else { return }
        settings.save()
        onSceneChange(RainOptions.scene)
    }

    @objc private func treesChanged(_ sender: Any?) {
        var settings = RainSettings.load()
        settings.season = Season(rawValue: seasons.indexOfSelectedItem) ?? .summer
        settings.daylight = daylight.floatValue
        settings.lamps = lamps.floatValue
        settings.windowLight = windowLight.floatValue
        settings.density = density.floatValue
        apply(settings)
    }

    /// Puts the sliders back; the season stays as chosen.
    @objc private func restoreDefaults(_ sender: Any?) {
        let stored = RainSettings.load()
        var settings = RainSettings()
        settings.season = stored.season
        settings.seed = stored.seed
        apply(settings)
    }

    @objc private func toggled(_ sender: NSSwitch) {
        let on = sender.state == .on
        RainOptions.showClock = on
        onClockChange(on)
    }

    @objc private func sceneChosen(_ sender: NSPopUpButton) {
        let i = max(0, sender.indexOfSelectedItem)
        let scene = RainScene.allCases[min(i, RainScene.allCases.count - 1)]
        RainOptions.scene = scene
        showTrees(RainSettings.load())
        onSceneChange(scene)
    }

    @objc private func close(_ sender: Any?) {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else if reusable {
            window.orderOut(nil)
        } else {
            window.close()
        }
    }
}

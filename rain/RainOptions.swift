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

    /// The scene controls, in the same languages: scene, season, city street at night,
    /// trees in the breeze, summer, autumn, daylight, lamps, window light, trees,
    /// restore defaults.
    private static let sceneTable: [String: [String]] = [
        "en": ["Scene", "Season", "City street at night", "Trees in the breeze", "Summer", "Autumn", "Daylight", "Lamps", "Window light", "Trees", "Restore Defaults"],
        "ar": ["المشهد", "الفصل", "شارع المدينة ليلاً", "أشجار في النسيم", "الصيف", "الخريف", "ضوء النهار", "المصابيح", "ضوء النافذة", "الأشجار", "استعادة الإعدادات الافتراضية"],
        "bg": ["Сцена", "Сезон", "Градска улица през нощта", "Дървета на вятъра", "Лято", "Есен", "Дневна светлина", "Лампи", "Светлина от прозореца", "Дървета", "Възстанови стандартните"],
        "bn": ["দৃশ্য", "ঋতু", "রাতের শহরের রাস্তা", "হাওয়ায় দোলা গাছ", "গ্রীষ্ম", "শরৎ", "দিনের আলো", "বাতি", "জানালার আলো", "গাছ", "ডিফল্ট পুনরুদ্ধার করুন"],
        "ca": ["Escena", "Estació", "Carrer de ciutat de nit", "Arbres a la brisa", "Estiu", "Tardor", "Llum de dia", "Fanals", "Llum de la finestra", "Arbres", "Restaura els valors per defecte"],
        "cs": ["Scéna", "Roční období", "Noční ulice ve městě", "Stromy ve vánku", "Léto", "Podzim", "Denní světlo", "Lampy", "Světlo z okna", "Stromy", "Obnovit výchozí"],
        "da": ["Scene", "Årstid", "Bygade om natten", "Træer i brisen", "Sommer", "Efterår", "Dagslys", "Lamper", "Lys fra vinduet", "Træer", "Gendan standarder"],
        "de": ["Szene", "Jahreszeit", "Stadtstraße bei Nacht", "Bäume im Wind", "Sommer", "Herbst", "Tageslicht", "Laternen", "Fensterlicht", "Bäume", "Standard wiederherstellen"],
        "el": ["Σκηνή", "Εποχή", "Δρόμος της πόλης τη νύχτα", "Δέντρα στο αεράκι", "Καλοκαίρι", "Φθινόπωρο", "Φως ημέρας", "Φανάρια", "Φως παραθύρου", "Δέντρα", "Επαναφορά προεπιλογών"],
        "es": ["Escena", "Estación", "Calle de ciudad de noche", "Árboles en la brisa", "Verano", "Otoño", "Luz del día", "Farolas", "Luz de la ventana", "Árboles", "Restaurar valores por omisión"],
        "et": ["Stseen", "Aastaaeg", "Linnatänav öösel", "Puud tuules", "Suvi", "Sügis", "Päevavalgus", "Lambid", "Aknavalgus", "Puud", "Taasta vaikeväärtused"],
        "fi": ["Näkymä", "Vuodenaika", "Kaupungin katu yöllä", "Puut tuulessa", "Kesä", "Syksy", "Päivänvalo", "Lamput", "Ikkunan valo", "Puut", "Palauta oletukset"],
        "fr": ["Scène", "Saison", "Rue de ville la nuit", "Arbres dans la brise", "Été", "Automne", "Lumière du jour", "Lampadaires", "Lumière de la fenêtre", "Arbres", "Rétablir les réglages par défaut"],
        "gu": ["દૃશ્ય", "ઋતુ", "રાત્રે શહેરની શેરી", "પવનમાં ઝૂલતાં વૃક્ષો", "ઉનાળો", "પાનખર", "દિવસનો પ્રકાશ", "દીવા", "બારીનો પ્રકાશ", "વૃક્ષો", "ડિફૉલ્ટ પુનઃસ્થાપિત કરો"],
        "he": ["סצנה", "עונה", "רחוב עירוני בלילה", "עצים ברוח", "קיץ", "סתיו", "אור יום", "פנסים", "אור מהחלון", "עצים", "שחזור ברירות מחדל"],
        "hi": ["दृश्य", "ऋतु", "रात में शहर की सड़क", "हवा में झूमते पेड़", "ग्रीष्म", "शरद", "दिन का उजाला", "लैंप", "खिड़की की रोशनी", "पेड़", "डिफ़ॉल्ट रीस्टोर करें"],
        "hr": ["Prizor", "Godišnje doba", "Gradska ulica noću", "Drveće na povjetarcu", "Ljeto", "Jesen", "Dnevno svjetlo", "Svjetiljke", "Svjetlo s prozora", "Drveće", "Vrati zadano"],
        "hu": ["Jelenet", "Évszak", "Városi utca éjjel", "Fák a szélben", "Nyár", "Ősz", "Nappali fény", "Lámpák", "Ablakfény", "Fák", "Alapértékek visszaállítása"],
        "id": ["Adegan", "Musim", "Jalan kota di malam hari", "Pepohonan tertiup angin", "Musim panas", "Musim gugur", "Cahaya siang", "Lampu", "Cahaya jendela", "Pepohonan", "Pulihkan Default"],
        "it": ["Scena", "Stagione", "Strada di città di notte", "Alberi nella brezza", "Estate", "Autunno", "Luce del giorno", "Lampioni", "Luce della finestra", "Alberi", "Ripristina default"],
        "ja": ["シーン", "季節", "夜の街角", "そよ風に揺れる木々", "夏", "秋", "日の光", "街灯", "窓明かり", "木々", "デフォルトに戻す"],
        "kk": ["Көрініс", "Маусым", "Түнгі қала көшесі", "Самалдағы ағаштар", "Жаз", "Күз", "Күндізгі жарық", "Шамдар", "Терезе жарығы", "Ағаштар", "Әдепкіні қалпына келтіру"],
        "kn": ["ದೃಶ್ಯ", "ಋತು", "ರಾತ್ರಿಯ ನಗರ ಬೀದಿ", "ಗಾಳಿಯಲ್ಲಿ ತೂಗುವ ಮರಗಳು", "ಬೇಸಿಗೆ", "ಶರತ್ಕಾಲ", "ಹಗಲು ಬೆಳಕು", "ದೀಪಗಳು", "ಕಿಟಕಿಯ ಬೆಳಕು", "ಮರಗಳು", "ಡೀಫಾಲ್ಟ್‌ಗಳನ್ನು ಮರುಸ್ಥಾಪಿಸಿ"],
        "ko": ["장면", "계절", "밤의 도시 거리", "산들바람 속 나무", "여름", "가을", "일광", "가로등", "창문 불빛", "나무", "기본값으로 복원"],
        "lt": ["Scena", "Metų laikas", "Miesto gatvė naktį", "Medžiai vėjyje", "Vasara", "Ruduo", "Dienos šviesa", "Žibintai", "Lango šviesa", "Medžiai", "Atkurti numatytuosius"],
        "lv": ["Aina", "Gadalaiks", "Pilsētas iela naktī", "Koki vējā", "Vasara", "Rudens", "Dienasgaisma", "Laternas", "Loga gaisma", "Koki", "Atjaunot noklusējumus"],
        "ml": ["രംഗം", "ഋതു", "രാത്രിയിലെ നഗരവീഥി", "കാറ്റിലാടുന്ന മരങ്ങൾ", "വേനൽ", "ശരത്കാലം", "പകൽവെളിച്ചം", "വിളക്കുകൾ", "ജനാലവെളിച്ചം", "മരങ്ങൾ", "ഡിഫോൾട്ടുകൾ പുനഃസ്ഥാപിക്കുക"],
        "mr": ["दृश्य", "ऋतू", "रात्रीचा शहरातील रस्ता", "वाऱ्यावर डोलणारी झाडे", "उन्हाळा", "शरद", "दिवसाचा प्रकाश", "दिवे", "खिडकीचा प्रकाश", "झाडे", "डीफॉल्ट पुनर्संचयित करा"],
        "ms": ["Adegan", "Musim", "Jalan bandar pada waktu malam", "Pokok ditiup bayu", "Musim panas", "Musim luruh", "Cahaya siang", "Lampu", "Cahaya tingkap", "Pokok", "Pulihkan Lalai"],
        "nb": ["Scene", "Årstid", "Bygate om natten", "Trær i brisen", "Sommer", "Høst", "Dagslys", "Lykter", "Lys fra vinduet", "Trær", "Gjenopprett standarder"],
        "nl": ["Scène", "Seizoen", "Stadsstraat bij nacht", "Bomen in de wind", "Zomer", "Herfst", "Daglicht", "Lantaarns", "Licht van het raam", "Bomen", "Herstel standaardwaarden"],
        "or": ["ଦୃଶ୍ୟ", "ଋତୁ", "ରାତିର ସହର ରାସ୍ତା", "ପବନରେ ଦୋହଲୁଥିବା ଗଛ", "ଗ୍ରୀଷ୍ମ", "ଶରତ", "ଦିନର ଆଲୋକ", "ବତୀ", "ଝରକାର ଆଲୋକ", "ଗଛ", "ଡିଫଲ୍ଟ ପୁନଃସ୍ଥାପନ କରନ୍ତୁ"],
        "pa": ["ਦ੍ਰਿਸ਼", "ਰੁੱਤ", "ਰਾਤ ਨੂੰ ਸ਼ਹਿਰ ਦੀ ਗਲੀ", "ਹਵਾ ਵਿੱਚ ਝੂਲਦੇ ਰੁੱਖ", "ਗਰਮੀ", "ਪੱਤਝੜ", "ਦਿਨ ਦੀ ਰੌਸ਼ਨੀ", "ਲੈਂਪ", "ਖਿੜਕੀ ਦੀ ਰੌਸ਼ਨੀ", "ਰੁੱਖ", "ਡਿਫੌਲਟ ਰੀਸਟੋਰ ਕਰੋ"],
        "pl": ["Scena", "Pora roku", "Miejska ulica nocą", "Drzewa na wietrze", "Lato", "Jesień", "Światło dzienne", "Latarnie", "Światło z okna", "Drzewa", "Przywróć domyślne"],
        "pt": ["Cena", "Estação", "Rua da cidade à noite", "Árvores na brisa", "Verão", "Outono", "Luz do dia", "Lâmpadas", "Luz da janela", "Árvores", "Restaurar padrões"],
        "ro": ["Scenă", "Anotimp", "Stradă de oraș noaptea", "Copaci în adiere", "Vară", "Toamnă", "Lumina zilei", "Felinare", "Lumina ferestrei", "Copaci", "Restaurează valorile implicite"],
        "ru": ["Сцена", "Время года", "Городская улица ночью", "Деревья на ветру", "Лето", "Осень", "Дневной свет", "Фонари", "Свет из окна", "Деревья", "Восстановить настройки по умолчанию"],
        "sk": ["Scéna", "Ročné obdobie", "Nočná ulica v meste", "Stromy vo vánku", "Leto", "Jeseň", "Denné svetlo", "Lampy", "Svetlo z okna", "Stromy", "Obnoviť predvolené"],
        "sl": ["Prizor", "Letni čas", "Mestna ulica ponoči", "Drevesa v vetriču", "Poletje", "Jesen", "Dnevna svetloba", "Svetilke", "Svetloba z okna", "Drevesa", "Obnovi privzeto"],
        "sr": ["Сцена", "Годишње доба", "Градска улица ноћу", "Дрвеће на поветарцу", "Лето", "Јесен", "Дневна светлост", "Светиљке", "Светло са прозора", "Дрвеће", "Врати подразумевано"],
        "sv": ["Scen", "Årstid", "Stadsgata om natten", "Träd i brisen", "Sommar", "Höst", "Dagsljus", "Lyktor", "Ljus från fönstret", "Träd", "Återställ förval"],
        "ta": ["காட்சி", "பருவம்", "இரவில் நகரத் தெரு", "தென்றலில் அசையும் மரங்கள்", "கோடை", "இலையுதிர் காலம்", "பகல் வெளிச்சம்", "விளக்குகள்", "ஜன்னல் வெளிச்சம்", "மரங்கள்", "இயல்புநிலைகளை மீட்டமை"],
        "te": ["దృశ్యం", "ఋతువు", "రాత్రి నగర వీధి", "గాలిలో ఊగే చెట్లు", "వేసవి", "శరదృతువు", "పగటి వెలుగు", "దీపాలు", "కిటికీ వెలుగు", "చెట్లు", "డిఫాల్ట్‌లను పునరుద్ధరించు"],
        "th": ["ฉาก", "ฤดู", "ถนนในเมืองยามค่ำคืน", "ต้นไม้ในสายลม", "ฤดูร้อน", "ฤดูใบไม้ร่วง", "แสงกลางวัน", "โคมไฟ", "แสงจากหน้าต่าง", "ต้นไม้", "คืนค่าเริ่มต้น"],
        "tr": ["Sahne", "Mevsim", "Gece şehir sokağı", "Esintide ağaçlar", "Yaz", "Sonbahar", "Gün ışığı", "Lambalar", "Pencere ışığı", "Ağaçlar", "Saptanmışlara Dön"],
        "uk": ["Сцена", "Пора року", "Міська вулиця вночі", "Дерева на вітрі", "Літо", "Осінь", "Денне світло", "Ліхтарі", "Світло з вікна", "Дерева", "Відновити типові"],
        "ur": ["منظر", "موسم", "رات میں شہر کی گلی", "ہوا میں جھومتے درخت", "گرما", "خزاں", "دن کی روشنی", "لیمپ", "کھڑکی کی روشنی", "درخت", "ڈیفالٹ بحال کریں"],
        "vi": ["Cảnh", "Mùa", "Phố đêm", "Hàng cây trong gió", "Mùa hè", "Mùa thu", "Ánh sáng ban ngày", "Đèn", "Ánh sáng cửa sổ", "Cây", "Khôi phục mặc định"],
        "zh-Hans": ["场景", "季节", "夜晚的城市街道", "微风中的树木", "夏季", "秋季", "日光", "路灯", "窗户灯光", "树木", "恢复默认"],
        "zh-Hant": ["場景", "季節", "夜晚的城市街道", "微風中的樹木", "夏季", "秋季", "日光", "路燈", "窗戶燈光", "樹木", "還原預設值"],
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

    private static var entry: (String, String) { table[language]! }
    private static func sceneEntry(_ index: Int) -> String { (sceneTable[language] ?? sceneTable["en"]!)[index] }

    static var showClock: String { entry.0 }
    static var done: String { entry.1 }

    static var scene: String { sceneEntry(0) }
    static var season: String { sceneEntry(1) }
    static var cityStreet: String { sceneEntry(2) }
    static var treesInTheBreeze: String { sceneEntry(3) }
    static var summer: String { sceneEntry(4) }
    static var autumn: String { sceneEntry(5) }
    static var daylight: String { sceneEntry(6) }
    static var lamps: String { sceneEntry(7) }
    static var windowLight: String { sceneEntry(8) }
    static var trees: String { sceneEntry(9) }
    static var restoreDefaults: String { sceneEntry(10) }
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

        // The scene behind the glass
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
            titled(RainStrings.scene, scenePopUp),
            titled(RainStrings.season, seasonPopUp),
            titled(RainStrings.daylight, daylight),
            titled(RainStrings.lamps, lamps),
            titled(RainStrings.windowLight, windowLight),
            titled(RainStrings.trees, density)
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.row(at: 2).topPadding = 8      // the sliders belong to the trees

        restore.title = RainStrings.restoreDefaults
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

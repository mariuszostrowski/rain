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
import os

enum RainOptions {
    private static let showClockKey = "ShowClock"
    private static let sceneKey = "Scene"
    private static let heavyRainKey = "HeavyRain"

    private static var defaults: ScreenSaverDefaults? {
        let id = Bundle(for: RainView.self).bundleIdentifier ?? "Rain"
        let d = ScreenSaverDefaults(forModuleWithName: id)
        d?.register(defaults: [showClockKey: false, sceneKey: RainScene.street.rawValue, heavyRainKey: false])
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

    static var heavyRain: Bool {
        get { defaults?.bool(forKey: heavyRainKey) ?? false }
        set {
            guard let d = defaults else { return }
            d.set(newValue, forKey: heavyRainKey)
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
    /// [language: (show clock, done, scene, heavy rain)] — every language macOS can be set to.
    private static let table: [String: (String, String, String, String)] = [
        "en": ("Show clock", "Done", "Scene", "Heavy rain"),
        "ar": ("إظهار الساعة", "تم", "المشهد", "مطر غزير"),
        "bg": ("Показвай часовник", "Готово", "Сцена", "Силен дъжд"),
        "bn": ("ঘড়ি দেখান", "সম্পন্ন", "দৃশ্য", "ভারী বৃষ্টি"),
        "ca": ("Mostra el rellotge", "Fet", "Escena", "Pluja intensa"),
        "cs": ("Zobrazovat hodiny", "Hotovo", "Scéna", "Silný déšť"),
        "da": ("Vis ur", "Færdig", "Scene", "Kraftig regn"),
        "de": ("Uhr anzeigen", "Fertig", "Szene", "Starker Regen"),
        "el": ("Εμφάνιση ρολογιού", "Τέλος", "Σκηνή", "Έντονη βροχή"),
        "es": ("Mostrar reloj", "OK", "Escena", "Lluvia intensa"),
        "et": ("Kuva kell", "Valmis", "Stseen", "Tugev vihm"),
        "fi": ("Näytä kello", "Valmis", "Näkymä", "Rankkasade"),
        "fr": ("Afficher l’horloge", "OK", "Scène", "Pluie intense"),
        "gu": ("ઘડિયાળ બતાવો", "થઈ ગયું", "દૃશ્ય", "ભારે વરસાદ"),
        "he": ("הצגת שעון", "סיום", "סצנה", "גשם כבד"),
        "hi": ("घड़ी दिखाएँ", "पूर्ण", "दृश्य", "तेज़ बारिश"),
        "hr": ("Prikaži sat", "Gotovo", "Scena", "Jaka kiša"),
        "hu": ("Óra megjelenítése", "Kész", "Jelenet", "Erős eső"),
        "id": ("Tampilkan jam", "Selesai", "Adegan", "Hujan lebat"),
        "it": ("Mostra orologio", "Fine", "Scena", "Pioggia intensa"),
        "ja": ("時計を表示", "完了", "シーン", "強い雨"),
        "kk": ("Сағатты көрсету", "Дайын", "Көрініс", "Нөсер жаңбыр"),
        "kn": ("ಗಡಿಯಾರ ತೋರಿಸಿ", "ಮುಗಿದಿದೆ", "ದೃಶ್ಯ", "ಭಾರೀ ಮಳೆ"),
        "ko": ("시계 표시", "완료", "장면", "강한 비"),
        "lt": ("Rodyti laikrodį", "Atlikta", "Scena", "Smarkus lietus"),
        "lv": ("Rādīt pulksteni", "Gatavs", "Aina", "Stiprs lietus"),
        "ml": ("ക്ലോക്ക് കാണിക്കുക", "പൂർത്തിയായി", "ദൃശ്യം", "കനത്ത മഴ"),
        "mr": ("घड्याळ दाखवा", "पूर्ण झाले", "दृश्य", "मुसळधार पाऊस"),
        "ms": ("Tunjukkan jam", "Selesai", "Adegan", "Hujan lebat"),
        "nb": ("Vis klokke", "Ferdig", "Scene", "Kraftig regn"),
        "nl": ("Toon klok", "Gereed", "Scène", "Hevige regen"),
        "or": ("ଘଣ୍ଟା ଦେଖାନ୍ତୁ", "ହୋଇଗଲା", "ଦୃଶ୍ୟ", "ପ୍ରବଳ ବର୍ଷା"),
        "pa": ("ਘੜੀ ਦਿਖਾਓ", "ਹੋ ਗਿਆ", "ਦ੍ਰਿਸ਼", "ਭਾਰੀ ਮੀਂਹ"),
        "pl": ("Wyświetlaj zegar", "Gotowe", "Scena", "Intensywny deszcz"),
        "pt": ("Mostrar relógio", "OK", "Cena", "Chuva intensa"),
        "ro": ("Afișează ceasul", "Gata", "Scenă", "Ploaie torențială"),
        "ru": ("Показывать часы", "Готово", "Сцена", "Сильный дождь"),
        "sk": ("Zobrazovať hodiny", "Hotovo", "Scéna", "Silný dážď"),
        "sl": ("Prikaži uro", "Končano", "Prizor", "Močan dež"),
        "sr": ("Прикажи сат", "Готово", "Сцена", "Јака киша"),
        "sv": ("Visa klocka", "Klar", "Scen", "Kraftigt regn"),
        "ta": ("கடிகாரத்தைக் காட்டு", "முடிந்தது", "காட்சி", "கனமழை"),
        "te": ("గడియారం చూపించు", "పూర్తయింది", "దృశ్యం", "భారీ వర్షం"),
        "th": ("แสดงนาฬิกา", "เสร็จสิ้น", "ฉาก", "ฝนตกหนัก"),
        "tr": ("Saati göster", "Bitti", "Sahne", "Şiddetli yağmur"),
        "uk": ("Показувати годинник", "Готово", "Сцена", "Сильний дощ"),
        "ur": ("گھڑی دکھائیں", "ہو گیا", "منظر", "تیز بارش"),
        "vi": ("Hiển thị đồng hồ", "Xong", "Cảnh", "Mưa lớn"),
        "zh-Hans": ("显示时钟", "完成", "场景", "大雨"),
        "zh-Hant": ("顯示時鐘", "完成", "場景", "大雨"),
    ]

    private static var entry: (String, String, String, String) {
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

    /// [language: (Street, River, Skyscrapers, Landing, Airport)] — "Tokyo" stays the same everywhere.
    private static let sceneNames: [String: (String, String, String, String, String)] = [
        "ar": ("الشارع", "النهر", "ناطحات السحاب", "الهبوط", "المطار"),
        "bg": ("Улица", "Река", "Небостъргачи", "Кацане", "Летище"),
        "bn": ("রাস্তা", "নদী", "গগনচুম্বী", "অবতরণ", "বিমানবন্দর"),
        "ca": ("Carrer", "Riu", "Gratacels", "Aterratge", "Aeroport"),
        "cs": ("Ulice", "Řeka", "Mrakodrapy", "Přistání", "Letiště"),
        "da": ("Gade", "Flod", "Skyskrabere", "Landing", "Lufthavn"),
        "de": ("Straße", "Fluss", "Wolkenkratzer", "Landung", "Flughafen"),
        "el": ("Δρόμος", "Ποτάμι", "Ουρανοξύστες", "Προσγείωση", "Αεροδρόμιο"),
        "en": ("Street", "River", "Skyscrapers", "Landing", "Airport"),
        "es": ("Calle", "Río", "Rascacielos", "Aterrizaje", "Aeropuerto"),
        "et": ("Tänav", "Jõgi", "Pilvelõhkujad", "Maandumine", "Lennujaam"),
        "fi": ("Katu", "Joki", "Pilvenpiirtäjät", "Laskeutuminen", "Lentokenttä"),
        "fr": ("Rue", "Rivière", "Gratte-ciel", "Atterrissage", "Aéroport"),
        "gu": ("શેરી", "નદી", "ગગનચુંબી ઇમારતો", "ઉતરાણ", "હવાઈ મથક"),
        "he": ("רחוב", "נהר", "גורדי שחקים", "נחיתה", "שדה תעופה"),
        "hi": ("सड़क", "नदी", "गगनचुंबी इमारतें", "लैंडिंग", "हवाई अड्डा"),
        "hr": ("Ulica", "Rijeka", "Neboderi", "Slijetanje", "Zračna luka"),
        "hu": ("Utca", "Folyó", "Felhőkarcolók", "Leszállás", "Repülőtér"),
        "id": ("Jalan", "Sungai", "Gedung pencakar langit", "Pendaratan", "Bandara"),
        "it": ("Strada", "Fiume", "Grattacieli", "Atterraggio", "Aeroporto"),
        "ja": ("通り", "川", "高層ビル", "着陸", "空港"),
        "kk": ("Көше", "Өзен", "Зәулім ғимараттар", "Қону", "Әуежай"),
        "kn": ("ರಸ್ತೆ", "ನದಿ", "ಗಗನಚುಂಬಿ ಕಟ್ಟಡಗಳು", "ಇಳಿಯುವಿಕೆ", "ವಿಮಾನ ನಿಲ್ದಾಣ"),
        "ko": ("거리", "강", "고층 빌딩", "착륙", "공항"),
        "lt": ("Gatvė", "Upė", "Dangoraižiai", "Nusileidimas", "Oro uostas"),
        "lv": ("Iela", "Upe", "Debesskrāpji", "Nolaišanās", "Lidosta"),
        "ml": ("തെരുവ്", "നദി", "അംബരചുംബികൾ", "ലാൻഡിംഗ്", "വിമാനത്താവളം"),
        "mr": ("रस्ता", "नदी", "गगनचुंबी इमारती", "लँडिंग", "विमानतळ"),
        "ms": ("Jalan", "Sungai", "Pencakar langit", "Pendaratan", "Lapangan terbang"),
        "nb": ("Gate", "Elv", "Skyskrapere", "Landing", "Flyplass"),
        "nl": ("Straat", "Rivier", "Wolkenkrabbers", "Landing", "Luchthaven"),
        "or": ("ରାସ୍ତା", "ନଦୀ", "ଗଗନଚୁମ୍ବୀ ଅଟ୍ଟାଳିକା", "ଅବତରଣ", "ବିମାନବନ୍ଦର"),
        "pa": ("ਗਲੀ", "ਨਦੀ", "ਗਗਨਚੁੰਬੀ ਇਮਾਰਤਾਂ", "ਲੈਂਡਿੰਗ", "ਹਵਾਈ ਅੱਡਾ"),
        "pl": ("Ulica", "Rzeka", "Wieżowce", "Lądowanie", "Lotnisko"),
        "pt": ("Rua", "Rio", "Arranha-céus", "Pouso", "Aeroporto"),
        "ro": ("Stradă", "Râu", "Zgârie-nori", "Aterizare", "Aeroport"),
        "ru": ("Улица", "Река", "Небоскрёбы", "Посадка", "Аэропорт"),
        "sk": ("Ulica", "Rieka", "Mrakodrapy", "Pristátie", "Letisko"),
        "sl": ("Ulica", "Reka", "Nebotičniki", "Pristanek", "Letališče"),
        "sr": ("Улица", "Река", "Небодери", "Слетање", "Аеродром"),
        "sv": ("Gata", "Flod", "Skyskrapor", "Landning", "Flygplats"),
        "ta": ("தெரு", "நதி", "வானளாவிகள்", "தரையிறக்கம்", "விமான நிலையம்"),
        "te": ("వీధి", "నది", "ఆకాశహర్మ్యాలు", "ల్యాండింగ్", "విమానాశ్రయం"),
        "th": ("ถนน", "แม่น้ำ", "ตึกระฟ้า", "การลงจอด", "สนามบิน"),
        "tr": ("Sokak", "Nehir", "Gökdelenler", "İniş", "Havalimanı"),
        "uk": ("Вулиця", "Річка", "Хмарочоси", "Посадка", "Аеропорт"),
        "ur": ("گلی", "دریا", "فلک بوس عمارتیں", "لینڈنگ", "ہوائی اڈہ"),
        "vi": ("Đường phố", "Dòng sông", "Nhà chọc trời", "Hạ cánh", "Sân bay"),
        "zh-Hans": ("街道", "河流", "摩天大楼", "着陆", "机场"),
        "zh-Hant": ("街道", "河流", "摩天大樓", "降落", "機場"),
    ]

    /// The best match for the user's languages (Chinese script by region, Norwegian → Bokmål).
    private static func lookup<T>(_ t: [String: T]) -> T {
        for id in Locale.preferredLanguages {
            let locale = Locale(identifier: id)
            let language = locale.language.languageCode?.identifier ?? id
            if language == "zh" {
                let script = locale.language.script?.identifier
                let region = locale.region?.identifier
                let traditional = script == "Hant" || (script == nil && ["TW", "HK", "MO"].contains(region ?? ""))
                if let e = t[traditional ? "zh-Hant" : "zh-Hans"] { return e }
            }
            if language == "no" || language == "nn", let e = t["nb"] { return e }
            if let e = t[language] { return e }
        }
        return t["en"]!
    }

    /// The controls of the Trees scene, in the same languages: season, summer, autumn,
    /// daylight, lamps, window light, trees (the density slider), restore defaults, and the
    /// scene's own name, City Park.
    private static let treesTable: [String: [String]] = [
        "en": ["Season", "Summer", "Autumn", "Daylight", "Lamps", "Window light", "Trees", "Restore Defaults", "City Park"],
        "ar": ["الفصل", "الصيف", "الخريف", "ضوء النهار", "المصابيح", "ضوء النافذة", "الأشجار", "استعادة الإعدادات الافتراضية", "حديقة المدينة"],
        "bg": ["Сезон", "Лято", "Есен", "Дневна светлина", "Лампи", "Светлина от прозореца", "Дървета", "Възстанови стандартните", "Градски парк"],
        "bn": ["ঋতু", "গ্রীষ্ম", "শরৎ", "দিনের আলো", "বাতি", "জানালার আলো", "গাছ", "ডিফল্ট পুনরুদ্ধার করুন", "শহরের পার্ক"],
        "ca": ["Estació", "Estiu", "Tardor", "Llum de dia", "Fanals", "Llum de la finestra", "Arbres", "Restaura els valors per defecte", "Parc urbà"],
        "cs": ["Roční období", "Léto", "Podzim", "Denní světlo", "Lampy", "Světlo z okna", "Stromy", "Obnovit výchozí", "Městský park"],
        "da": ["Årstid", "Sommer", "Efterår", "Dagslys", "Lamper", "Lys fra vinduet", "Træer", "Gendan standarder", "Byens park"],
        "de": ["Jahreszeit", "Sommer", "Herbst", "Tageslicht", "Laternen", "Fensterlicht", "Bäume", "Standard wiederherstellen", "Stadtpark"],
        "el": ["Εποχή", "Καλοκαίρι", "Φθινόπωρο", "Φως ημέρας", "Φανάρια", "Φως παραθύρου", "Δέντρα", "Επαναφορά προεπιλογών", "Πάρκο της πόλης"],
        "es": ["Estación", "Verano", "Otoño", "Luz del día", "Farolas", "Luz de la ventana", "Árboles", "Restaurar valores por omisión", "Parque urbano"],
        "et": ["Aastaaeg", "Suvi", "Sügis", "Päevavalgus", "Lambid", "Aknavalgus", "Puud", "Taasta vaikeväärtused", "Linnapark"],
        "fi": ["Vuodenaika", "Kesä", "Syksy", "Päivänvalo", "Lamput", "Ikkunan valo", "Puut", "Palauta oletukset", "Kaupunkipuisto"],
        "fr": ["Saison", "Été", "Automne", "Lumière du jour", "Lampadaires", "Lumière de la fenêtre", "Arbres", "Rétablir les réglages par défaut", "Parc urbain"],
        "gu": ["ઋતુ", "ઉનાળો", "પાનખર", "દિવસનો પ્રકાશ", "દીવા", "બારીનો પ્રકાશ", "વૃક્ષો", "ડિફૉલ્ટ પુનઃસ્થાપિત કરો", "શહેરનો બગીચો"],
        "he": ["עונה", "קיץ", "סתיו", "אור יום", "פנסים", "אור מהחלון", "עצים", "שחזור ברירות מחדל", "פארק עירוני"],
        "hi": ["ऋतु", "ग्रीष्म", "शरद", "दिन का उजाला", "लैंप", "खिड़की की रोशनी", "पेड़", "डिफ़ॉल्ट रीस्टोर करें", "शहर का पार्क"],
        "hr": ["Godišnje doba", "Ljeto", "Jesen", "Dnevno svjetlo", "Svjetiljke", "Svjetlo s prozora", "Drveće", "Vrati zadano", "Gradski park"],
        "hu": ["Évszak", "Nyár", "Ősz", "Nappali fény", "Lámpák", "Ablakfény", "Fák", "Alapértékek visszaállítása", "Városi park"],
        "id": ["Musim", "Musim panas", "Musim gugur", "Cahaya siang", "Lampu", "Cahaya jendela", "Pepohonan", "Pulihkan Default", "Taman kota"],
        "it": ["Stagione", "Estate", "Autunno", "Luce del giorno", "Lampioni", "Luce della finestra", "Alberi", "Ripristina default", "Parco cittadino"],
        "ja": ["季節", "夏", "秋", "日の光", "街灯", "窓明かり", "木々", "デフォルトに戻す", "都会の公園"],
        "kk": ["Маусым", "Жаз", "Күз", "Күндізгі жарық", "Шамдар", "Терезе жарығы", "Ағаштар", "Әдепкіні қалпына келтіру", "Қалалық саябақ"],
        "kn": ["ಋತು", "ಬೇಸಿಗೆ", "ಶರತ್ಕಾಲ", "ಹಗಲು ಬೆಳಕು", "ದೀಪಗಳು", "ಕಿಟಕಿಯ ಬೆಳಕು", "ಮರಗಳು", "ಡೀಫಾಲ್ಟ್‌ಗಳನ್ನು ಮರುಸ್ಥಾಪಿಸಿ", "ನಗರ ಉದ್ಯಾನ"],
        "ko": ["계절", "여름", "가을", "일광", "가로등", "창문 불빛", "나무", "기본값으로 복원", "도시 공원"],
        "lt": ["Metų laikas", "Vasara", "Ruduo", "Dienos šviesa", "Žibintai", "Lango šviesa", "Medžiai", "Atkurti numatytuosius", "Miesto parkas"],
        "lv": ["Gadalaiks", "Vasara", "Rudens", "Dienasgaisma", "Laternas", "Loga gaisma", "Koki", "Atjaunot noklusējumus", "Pilsētas parks"],
        "ml": ["ഋതു", "വേനൽ", "ശരത്കാലം", "പകൽവെളിച്ചം", "വിളക്കുകൾ", "ജനാലവെളിച്ചം", "മരങ്ങൾ", "ഡിഫോൾട്ടുകൾ പുനഃസ്ഥാപിക്കുക", "നഗര ഉദ്യാനം"],
        "mr": ["ऋतू", "उन्हाळा", "शरद", "दिवसाचा प्रकाश", "दिवे", "खिडकीचा प्रकाश", "झाडे", "डीफॉल्ट पुनर्संचयित करा", "शहरातील उद्यान"],
        "ms": ["Musim", "Musim panas", "Musim luruh", "Cahaya siang", "Lampu", "Cahaya tingkap", "Pokok", "Pulihkan Lalai", "Taman bandar"],
        "nb": ["Årstid", "Sommer", "Høst", "Dagslys", "Lykter", "Lys fra vinduet", "Trær", "Gjenopprett standarder", "Bypark"],
        "nl": ["Seizoen", "Zomer", "Herfst", "Daglicht", "Lantaarns", "Licht van het raam", "Bomen", "Herstel standaardwaarden", "Stadspark"],
        "or": ["ଋତୁ", "ଗ୍ରୀଷ୍ମ", "ଶରତ", "ଦିନର ଆଲୋକ", "ବତୀ", "ଝରକାର ଆଲୋକ", "ଗଛ", "ଡିଫଲ୍ଟ ପୁନଃସ୍ଥାପନ କରନ୍ତୁ", "ସହର ଉଦ୍ୟାନ"],
        "pa": ["ਰੁੱਤ", "ਗਰਮੀ", "ਪੱਤਝੜ", "ਦਿਨ ਦੀ ਰੌਸ਼ਨੀ", "ਲੈਂਪ", "ਖਿੜਕੀ ਦੀ ਰੌਸ਼ਨੀ", "ਰੁੱਖ", "ਡਿਫੌਲਟ ਰੀਸਟੋਰ ਕਰੋ", "ਸ਼ਹਿਰੀ ਪਾਰਕ"],
        "pl": ["Pora roku", "Lato", "Jesień", "Światło dzienne", "Latarnie", "Światło z okna", "Drzewa", "Przywróć domyślne", "Park miejski"],
        "pt": ["Estação", "Verão", "Outono", "Luz do dia", "Lâmpadas", "Luz da janela", "Árvores", "Restaurar padrões", "Parque urbano"],
        "ro": ["Anotimp", "Vară", "Toamnă", "Lumina zilei", "Felinare", "Lumina ferestrei", "Copaci", "Restaurează valorile implicite", "Parc urban"],
        "ru": ["Время года", "Лето", "Осень", "Дневной свет", "Фонари", "Свет из окна", "Деревья", "Восстановить настройки по умолчанию", "Городской парк"],
        "sk": ["Ročné obdobie", "Leto", "Jeseň", "Denné svetlo", "Lampy", "Svetlo z okna", "Stromy", "Obnoviť predvolené", "Mestský park"],
        "sl": ["Letni čas", "Poletje", "Jesen", "Dnevna svetloba", "Svetilke", "Svetloba z okna", "Drevesa", "Obnovi privzeto", "Mestni park"],
        "sr": ["Годишње доба", "Лето", "Јесен", "Дневна светлост", "Светиљке", "Светло са прозора", "Дрвеће", "Врати подразумевано", "Градски парк"],
        "sv": ["Årstid", "Sommar", "Höst", "Dagsljus", "Lyktor", "Ljus från fönstret", "Träd", "Återställ förval", "Stadspark"],
        "ta": ["பருவம்", "கோடை", "இலையுதிர் காலம்", "பகல் வெளிச்சம்", "விளக்குகள்", "ஜன்னல் வெளிச்சம்", "மரங்கள்", "இயல்புநிலைகளை மீட்டமை", "நகரப் பூங்கா"],
        "te": ["ఋతువు", "వేసవి", "శరదృతువు", "పగటి వెలుగు", "దీపాలు", "కిటికీ వెలుగు", "చెట్లు", "డిఫాల్ట్‌లను పునరుద్ధరించు", "నగర ఉద్యానవనం"],
        "th": ["ฤดู", "ฤดูร้อน", "ฤดูใบไม้ร่วง", "แสงกลางวัน", "โคมไฟ", "แสงจากหน้าต่าง", "ต้นไม้", "คืนค่าเริ่มต้น", "สวนสาธารณะในเมือง"],
        "tr": ["Mevsim", "Yaz", "Sonbahar", "Gün ışığı", "Lambalar", "Pencere ışığı", "Ağaçlar", "Saptanmışlara Dön", "Şehir parkı"],
        "uk": ["Пора року", "Літо", "Осінь", "Денне світло", "Ліхтарі", "Світло з вікна", "Дерева", "Відновити типові", "Міський парк"],
        "ur": ["موسم", "گرما", "خزاں", "دن کی روشنی", "لیمپ", "کھڑکی کی روشنی", "درخت", "ڈیفالٹ بحال کریں", "شہری پارک"],
        "vi": ["Mùa", "Mùa hè", "Mùa thu", "Ánh sáng ban ngày", "Đèn", "Ánh sáng cửa sổ", "Cây", "Khôi phục mặc định", "Công viên thành phố"],
        "zh-Hans": ["季节", "夏季", "秋季", "日光", "路灯", "窗户灯光", "树木", "恢复默认", "城市公园"],
        "zh-Hant": ["季節", "夏季", "秋季", "日光", "路燈", "窗戶燈光", "樹木", "還原預設值", "城市公園"],
    ]

    static var season: String { lookup(treesTable)[0] }
    static var summer: String { lookup(treesTable)[1] }
    static var autumn: String { lookup(treesTable)[2] }
    static var daylight: String { lookup(treesTable)[3] }
    static var lamps: String { lookup(treesTable)[4] }
    static var windowLight: String { lookup(treesTable)[5] }
    static var trees: String { lookup(treesTable)[6] }
    static var restoreDefaults: String { lookup(treesTable)[7] }
    static var cityPark: String { lookup(treesTable)[8] }

    static var street: String { lookup(sceneNames).0 }
    static var river: String { lookup(sceneNames).1 }
    static var towers: String { lookup(sceneNames).2 }
    static var landing: String { lookup(sceneNames).3 }
    static var airport: String { lookup(sceneNames).4 }

    static var showClock: String { entry.0 }
    static var done: String { entry.1 }
    static var scene: String { entry.2 }
    static var heavyRain: String { entry.3 }
}

/// Diagnostics: `log stream --predicate 'subsystem == "com.mariuszostrowski.Rain"' --level debug`
let rainLog = Logger(subsystem: "com.mariuszostrowski.Rain", category: "options")

// MARK: - Options sheet

final class RainOptionsSheet: NSObject {

    let window: NSWindow
    private let oneShot: Bool
    private let toggle = NSSwitch()
    private let heavyToggle = NSSwitch()
    private let scenes = NSPopUpButton(frame: .zero, pullsDown: false)
    var onClockChange: (Bool) -> Void = { _ in }
    /// Also called when a setting of the Trees scene changes: the scene is then rebuilt.
    var onSceneChange: (RainScene) -> Void = { _ in }
    var onHeavyRainChange: (Bool) -> Void = { _ in }

    // the Trees scene's own settings, shown only while it is the chosen scene
    private let seasons = NSPopUpButton(frame: .zero, pullsDown: false)
    private let daylight = RainOptionsSheet.slider(RainSettings.daylightRange)
    private let lamps = RainOptionsSheet.slider(RainSettings.lampsRange)
    private let windowLight = RainOptionsSheet.slider(RainSettings.windowLightRange)
    private let density = RainOptionsSheet.slider(RainSettings.densityRange)
    private var treeRows: [NSView] = []

    /// A slider that reports once, when it is let go: every change regrows the trees.
    private static func slider(_ range: ClosedRange<Float>) -> NSSlider {
        let slider = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound), target: nil, action: nil)
        slider.isContinuous = false
        slider.widthAnchor.constraint(equalToConstant: 170).isActive = true
        return slider
    }

    /// A new sheet is made for every request (see `RainView.configureSheet`); the window is
    /// never released on close, so the host can't end up holding a dead one.
    ///
    /// `oneShot` is for macOS 27 (see `RainView.freshConfigureSheet`), where the sheet is
    /// shown reliably only as a deferred window that is closed for good when done.
    init(oneShot: Bool = false) {
        self.oneShot = oneShot
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 160),
                          styleMask: [.titled], backing: .buffered, defer: oneShot)
        if !oneShot { window.isReleasedWhenClosed = false }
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
        heavyToggle.state = RainOptions.heavyRain ? .on : .off
        heavyToggle.target = self
        heavyToggle.action = #selector(heavyToggled(_:))
        let heavyRow = row(RainStrings.heavyRain, heavyToggle)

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
                    row(RainStrings.trees, density), restoreRow]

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

        let stack = NSStackView(views: [title, link, separator, sceneRow] + treeRows + [heavyRow, clockRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.setCustomSpacing(2, after: title)
        stack.setCustomSpacing(14, after: link)
        stack.setCustomSpacing(16, after: separator)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [separator, sceneRow, heavyRow, clockRow, buttons] + treeRows {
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
        showTrees(RainSettings.load())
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

    private static let projectURL = URL(string: "https://mariuszostrowski.com/rain")!

    @objc private func openProjectPage(_ sender: Any?) {
        NSWorkspace.shared.open(Self.projectURL)
    }

    /// Shows the stored settings (they may have changed since the sheet was last open).
    func refresh() {
        toggle.state = RainOptions.showClock ? .on : .off
        heavyToggle.state = RainOptions.heavyRain ? .on : .off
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

    @objc private func heavyToggled(_ sender: NSSwitch) {
        let on = sender.state == .on
        RainOptions.heavyRain = on
        onHeavyRainChange(on)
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
        dismiss()
    }

    /// Ends the sheet however it was presented, and takes it off screen.
    ///
    /// In the screen saver host the sheet is often not attached to any window we can see
    /// (`sheetParent` is nil): it was begun as an application-modal sheet. Taking it off
    /// screen without ending it leaves System Settings believing it is still open, and the
    /// Options button then does nothing until System Settings is restarted.
    func dismiss() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
            if oneShot { return }
        } else if oneShot {
            window.close()
            return
        } else if let parent = NSApp.windows.first(where: { $0.attachedSheet === window }) {
            parent.endSheet(window)
        } else if window.isSheet || window.isVisible {
            // the legacy application-modal sheet; called by selector to keep the deprecated API out of sight
            NSApp.perform(NSSelectorFromString("endSheet:"), with: window)
        }
        window.orderOut(nil)
        rainLog.debug("options sheet dismissed")
    }
}

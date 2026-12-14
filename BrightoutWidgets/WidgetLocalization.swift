import Foundation

enum WidgetL10n {
    private static let appGroupSuiteName = "group.forewiz"
    private static let languageOverrideKey = "forewiz.languageOverride.v1"

    static var currentLanguageCode: String {
        guard let defaults = UserDefaults(suiteName: appGroupSuiteName),
              let identifier = defaults.string(forKey: languageOverrideKey) else {
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("tr") ? "tr" : "en"
        }
        return identifier.hasPrefix("tr") ? "tr" : "en"
    }

    static var isTurkish: Bool { currentLanguageCode == "tr" }

    static func text(_ key: String) -> String {
        translations[key]?[currentLanguageCode] ?? key
    }

    private static let translations: [String: [String: String]] = [
        "widget_outdoor_label": [
            "en": "Outdoor",
            "tr": "Dışarısı"
        ],
        "widget_score_label": [
            "en": "Score",
            "tr": "Puan"
        ],
        "widget_forecast_title": [
            "en": "Forecast",
            "tr": "Tahmin"
        ],
        "widget_today": [
            "en": "Now",
            "tr": "Şimdi"
        ],
        "widget_placeholder_title": [
            "en": "Brightout",
            "tr": "Brightout"
        ],
        "widget_placeholder_msg": [
            "en": "Open the app to load weather data.",
            "tr": "Hava durumunu yüklemek için uygulamayı aç."
        ],
        "widget_no_data": [
            "en": "No data",
            "tr": "Veri yok"
        ],
        "widget_name": [
            "en": "Brightout",
            "tr": "Brightout"
        ],
        "widget_config_name": [
            "en": "Today's call",
            "tr": "Bugünün kararı"
        ],
        "widget_config_desc": [
            "en": "Go now, wait, or stay in, with the next 12 hours at a glance.",
            "tr": "Şimdi çık, bekle ya da içeride kal; önümüzdeki 12 saat bir bakışta."
        ],
        "widget_updated": [
            "en": "Updated",
            "tr": "Güncellendi"
        ],
        "widget_feels_like": [
            "en": "Feels like",
            "tr": "Hissedilen"
        ],
        "widget_humidity": [
            "en": "Humidity",
            "tr": "Nem"
        ],
        "widget_precip": [
            "en": "Precip",
            "tr": "Yağış"
        ],
        "widget_just_now": [
            "en": "Just now",
            "tr": "Az önce"
        ],
        "widget_min_ago": [
            "en": "%d min ago",
            "tr": "%d dk önce"
        ],
        "widget_waiting_title": [
            "en": "No forecast yet",
            "tr": "Henüz tahmin yok"
        ],
        "widget_waiting_msg": [
            "en": "Open Brightout once and your forecast shows up here.",
            "tr": "Brightout'u bir kez aç, tahminin burada görünsün."
        ],
        "widget_config_error": [
            "en": "No forecast",
            "tr": "Tahmin yok"
        ],
        "widget_config_error_msg": [
            "en": "Open Brightout to load it.",
            "tr": "Yüklemek için Brightout'u aç."
        ],
        "widget_corrupted_title": [
            "en": "Needs a refresh",
            "tr": "Yenilenmesi gerek"
        ],
        "widget_corrupted_msg": [
            "en": "Open Brightout to fix the widget.",
            "tr": "Widget'ı düzeltmek için Brightout'u aç."
        ],
        "widget_stale_title": [
            "en": "Out of date",
            "tr": "Güncel değil"
        ],
        "widget_stale_msg": [
            "en": "This is old. Open Brightout to refresh.",
            "tr": "Bu veri eski. Yenilemek için Brightout'u aç."
        ],
        "widget_tap_to_open": [
            "en": "Tap to open",
            "tr": "Açmak için dokun"
        ],
        "w_go": ["en": "Go now.", "tr": "Şimdi çık."],
        "w_go_until": ["en": "Good until about %@", "tr": "Saat %@ civarına kadar iyi"],
        "w_wait": ["en": "Go at %@.", "tr": "%@ çık."],
        "w_wait_from": ["en": "Not great until then", "tr": "O saate kadar pek iyi değil"],
        "w_skip": ["en": "Stay in.", "tr": "İçeride kal."],
        "w_skip_detail": ["en": "No good window soon", "tr": "Yakın saatlerde iyi bir aralık yok"],
        "w_signal_go": ["en": "GO", "tr": "ÇIK"],
        "w_signal_wait": ["en": "WAIT", "tr": "BEKLE"],
        "w_signal_skip": ["en": "SKIP", "tr": "KAL"],
        "w_next_hours": ["en": "NEXT 12 HOURS", "tr": "ÖNÜMÜZDEKİ 12 SAAT"],
        "w_rain": ["en": "%@ rain", "tr": "Yağış %@"],
    ]
}

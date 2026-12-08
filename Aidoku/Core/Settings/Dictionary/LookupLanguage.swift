//
//  LookupLanguage.swift
//  Aidoku
//
//  Created by GameFuzzy on 12/8/26.
//

extension DictionarySettings {
    /// The language the screenshot lookup screen pins OCR to, which also decides which dictionary
    /// family answers for the recognized text.
    enum LookupLanguage: String, SettingsValue, CaseIterable {
        case japanese = "ja"
        case simplifiedChinese = "zh-Hans"
        case traditionalChinese = "zh-Hant"

        var title: String {
            switch self {
                case .japanese: NSLocalizedString("LOOKUP_LANGUAGE_JAPANESE")
                case .simplifiedChinese: NSLocalizedString("LOOKUP_LANGUAGE_SIMPLIFIED_CHINESE")
                case .traditionalChinese: NSLocalizedString("LOOKUP_LANGUAGE_TRADITIONAL_CHINESE")
            }
        }

        /// The Vision recognition language identifier.
        var ocrLanguage: String {
            switch self {
                case .japanese: "ja-JP"
                case .simplifiedChinese: "zh-Hans"
                case .traditionalChinese: "zh-Hant"
            }
        }

        /// Shirabe is a Japanese dictionary app, so its button only belongs on Japanese lookups.
        var isJapanese: Bool {
            self == .japanese
        }
    }
}

//
//  LookupLanguage.swift
//  Aidoku
//
//  Created by GameFuzzy on 12/8/26.
//

import UIKit

extension DictionarySettings {
    /// The language the screenshot lookup screen pins OCR to, which also decides which dictionary
    /// family answers for the recognized text.
    enum LookupLanguage: String, SettingsValue, Codable, CaseIterable {
        case japanese = "ja"
        case simplifiedChinese = "zh-Hans"
        case traditionalChinese = "zh-Hant"
        /// Cantonese is a separate profile so a Jyutping dictionary cannot answer a Mandarin lookup.
        case cantonese = "yue"

        /// The external dictionary app the popup hands a headword to for this language.
        enum ExternalDictionary {
            case shirabe
            case pleco
        }

        var title: String {
            switch self {
                case .japanese: NSLocalizedString("LOOKUP_LANGUAGE_JAPANESE")
                case .simplifiedChinese: NSLocalizedString("LOOKUP_LANGUAGE_SIMPLIFIED_CHINESE")
                case .traditionalChinese: NSLocalizedString("LOOKUP_LANGUAGE_TRADITIONAL_CHINESE")
                case .cantonese: NSLocalizedString("LOOKUP_LANGUAGE_CANTONESE")
            }
        }

        /// The Vision recognition language identifier.
        var ocrLanguage: String {
            switch self {
                case .japanese: "ja-JP"
                case .simplifiedChinese: "zh-Hans"
                case .traditionalChinese: "zh-Hant"
                // Cantonese is written in the same characters; OCR cannot tell them apart
                case .cantonese: "zh-Hant"
            }
        }

        /// The script family a profile belongs to. Japanese and Chinese are the only families, and
        /// within Chinese both scripts share dictionaries: a CC-CEDICT entry answers 国 and 國, so a
        /// profile must not be starved because its dictionaries were tagged with the other script.
        enum Family {
            case japanese
            case chinese
            case cantonese
        }

        /// Japanese, Mandarin and Cantonese each answer only from their own dictionaries. The two
        /// Mandarin scripts share, because a CC-CEDICT or 萌典 entry is reachable from either.
        var family: Family {
            switch self {
                case .japanese: .japanese
                case .simplifiedChinese, .traditionalChinese: .chinese
                case .cantonese: .cantonese
            }
        }

        /// Shirabe Jisho is the Japanese dictionary app, Pleco the Chinese one.
        var externalDictionary: ExternalDictionary {
            switch self {
                case .japanese: .shirabe
                case .simplifiedChinese, .traditionalChinese, .cantonese: .pleco
            }
        }

        /// A URL that opens a search for `term` in this language's external dictionary app.
        ///
        /// Pleco's headword form (`df`) insists on one entry, so the search form (`s`) is used and
        /// homonyms all appear. Both schemes are declared in `LSApplicationQueriesSchemes`.
        func externalDictionaryURL(term: String) -> URL? {
            guard let encoded = term.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
                return nil
            }
            let string: String = switch externalDictionary {
                case .shirabe: "shirabelookup://search?w=\(encoded)"
                case .pleco: "plecoapi://x-callback-url/s?q=\(encoded)"
            }
            return URL(string: string)
        }

        /// The SF Symbol for the hand-off button.
        ///
        /// Checked against the running SDK instead of trusted: a symbol this iOS does not know would
        /// leave an invisible button, so an unavailable name falls back to the book glyph.
        var externalDictionarySymbol: String {
            let name: String = switch externalDictionary {
                case .shirabe: "book"
                case .pleco: "character.book.closed"
            }
            return UIImage(systemName: name) == nil ? "book" : name
        }
    }
}

//
//  DictionaryCatalog.swift
//  Aidoku
//
//  Created by GameFuzzy on 12/8/26.
//

import Foundation

/// A dictionary the app offers to download, before the user has installed it.
///
/// Every entry is a Yomitan-format zip from a GitHub release, so it imports through the same
/// `hoshidicts` path as a manually picked file.
struct DictionaryCatalogEntry: Identifiable, Sendable {
    var id: String { url.absoluteString }
    let title: String
    /// What the dictionary covers, shown under the title.
    let subtitle: String
    let url: URL
    /// The language the dictionary answers for, applied to the dictionaries the zip imports. `nil`
    /// would leave them untagged, which reads as Japanese.
    let language: DictionarySettings.LookupLanguage?
    /// Approximate download size, for the row's secondary text.
    let approximateSize: String
    /// The terms the dictionary data is offered under, kept next to the entry because the app is
    /// only the downloader.
    let licenseNote: String
}

/// The built-in offer of Chinese dictionaries on the dictionary list screen. Nothing here is
/// downloaded automatically; the list only renders a button per entry.
enum DictionaryCatalog {
    static let chineseDictionaries: [DictionaryCatalogEntry] = [
        .init(
            title: "CC-CEDICT",
            subtitle: NSLocalizedString("CATALOG_CC_CEDICT_SUBTITLE"),
            url: URL(string: "https://github.com/MarvNC/cc-cedict-yomitan/releases/latest/download/CC-CEDICT.zip")!,
            language: .simplifiedChinese,
            approximateSize: "7.7 MB",
            licenseNote: "CC BY-SA 4.0"
        ),
        .init(
            title: "CC-Canto",
            subtitle: NSLocalizedString("CATALOG_CC_CANTO_SUBTITLE"),
            url: URL(string: "https://github.com/MarvNC/cc-cedict-yomitan/releases/latest/download/CC-Canto.zip")!,
            language: .traditionalChinese,
            approximateSize: "1.7 MB",
            licenseNote: "CC BY-SA 3.0"
        ),
        .init(
            title: "萌典 國語辭典",
            subtitle: NSLocalizedString("CATALOG_MOE_DICT_SUBTITLE"),
            url: URL(
                string: "https://github.com/Fighter1/moe-dict-yomitan/releases/latest/download/moe-revised-pinyin.zip"
            )!,
            language: .traditionalChinese,
            approximateSize: "27 MB",
            licenseNote: "CC BY-ND 3.0 TW"
        ),
        .init(
            title: "漢語大詞典 (light)",
            subtitle: NSLocalizedString("CATALOG_HYDCD_SUBTITLE"),
            url: URL(
                string: "https://github.com/caocaochan/hydcd-yomitan/releases/latest/download/"
                    + "hydcd-qiding-yomitan-light.zip"
            )!,
            language: .traditionalChinese,
            approximateSize: "51 MB",
            licenseNote: "Private research use only"
        )
    ]

    /// The language a catalogue entry declares, found by the zip url an installed dictionary
    /// records. This is how a dictionary imported before the tags existed gets one without a
    /// second download: the index carries the release url it came from.
    static func language(forDownloadUrl url: String?) -> DictionarySettings.LookupLanguage? {
        guard let url else { return nil }
        return chineseDictionaries.first { $0.url.absoluteString == url }?.language
    }

    /// Whether a catalogue entry is already installed.
    ///
    /// The installed index records the zip it came from in `downloadUrl`, and the release asset URL
    /// is stable across revisions (the title is not: it carries a date). So that is the match.
    static func isInstalled(_ entry: DictionaryCatalogEntry, in dictionaries: [DictionaryInfo]) -> Bool {
        dictionaries.contains { $0.index.downloadUrl == entry.url.absoluteString }
    }
}

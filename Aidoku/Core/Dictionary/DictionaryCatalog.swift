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
            approximateSize: "7.7 MB",
            licenseNote: "CC BY-SA 4.0"
        ),
        .init(
            title: "萌典 國語辭典",
            subtitle: NSLocalizedString("CATALOG_MOE_DICT_SUBTITLE"),
            url: URL(
                string: "https://github.com/Fighter1/moe-dict-yomitan/releases/latest/download/moe-revised-pinyin.zip"
            )!,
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
            approximateSize: "51 MB",
            licenseNote: "Private research use only"
        )
    ]

    /// Whether a catalogue entry is already installed.
    ///
    /// The installed index records the zip it came from in `downloadUrl`, and the release asset URL
    /// is stable across revisions (the title is not: it carries a date). So that is the match.
    static func isInstalled(_ entry: DictionaryCatalogEntry, in dictionaries: [DictionaryInfo]) -> Bool {
        dictionaries.contains { $0.index.downloadUrl == entry.url.absoluteString }
    }
}

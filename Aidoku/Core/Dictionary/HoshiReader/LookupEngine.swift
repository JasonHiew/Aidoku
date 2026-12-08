//
//  LookupEngine.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//
//  Based on: https://github.com/Manhhao/Hoshi-Reader/blob/c31c9d0ce376ff83bf6a91d908bf9f8e0fb4947b/Core/LookupEngine.swift
//  Modified for use in Aidoku
//

import Foundation
import CHoshiDicts
import CxxStdlib

@available(iOS 18.0, macOS 15.0, *)
@MainActor
class LookupEngine {
    static let shared = LookupEngine()

    private nonisolated final class Bundle: @unchecked Sendable {
        var dictQuery = DictionaryQuery()
        var deinflector = Deinflector()
        var lookup: Lookup!

        init(termPaths: [URL], freqPaths: [URL], pitchPaths: [URL], kanjiPaths: [URL]) {
            for path in termPaths {
                dictQuery.add_term_dict(std.string(path.path(percentEncoded: false)))
            }
            for path in freqPaths {
                dictQuery.add_freq_dict(std.string(path.path(percentEncoded: false)))
            }
            for path in pitchPaths {
                dictQuery.add_pitch_dict(std.string(path.path(percentEncoded: false)))
            }
            for path in kanjiPaths {
                dictQuery.add_kanji_dict(std.string(path.path(percentEncoded: false)))
            }
            lookup = Lookup(&dictQuery, &deinflector)
        }
    }

    private var bundle: Bundle?
    private var generation = 0
    private var buildTask: Task<Void, Never>?

    var isReady: Bool {
        bundle != nil
    }

    private init() {}

    func buildQuery(termPaths: [URL], freqPaths: [URL], pitchPaths: [URL], kanjiPaths: [URL]) {
        generation += 1
        let token = generation
        let previous = buildTask
        buildTask = Task.detached(priority: .userInitiated) {
            await previous?.value
            guard await MainActor.run(body: { token == self.generation }) else { return }
            let newBundle = Bundle(termPaths: termPaths, freqPaths: freqPaths, pitchPaths: pitchPaths, kanjiPaths: kanjiPaths)
            await MainActor.run {
                guard token == self.generation else { return }
                self.bundle = newBundle
            }
        }
    }

    /// Looks `str` up in the one query that holds every enabled dictionary.
    ///
    /// - Parameter language: when non-nil, only the results that have a glossary from a dictionary
    ///   tagged with that language survive, and a result with no glossaries at all is dropped. The
    ///   query itself is never rebuilt per lookup, because that re-reads every term bank. `nil` keeps
    ///   the unfiltered behaviour.
    ///
    /// Either way the survivors are re-grouped to follow the dictionary list; see
    /// `regroupByDictionary(_:)`.
    /// - Parameter anchorOffset: characters at the front of `str` that sit before the tapped one. A
    ///   match no longer than this stops before the tap, so it is dropped: with the window widened
    ///   backwards, that is what keeps a word the tap landed inside instead of a neighbouring one.
    func lookup(
        _ str: String,
        maxResults: Int = 16,
        scanLength: Int = 16,
        language: DictionarySettings.LookupLanguage? = nil,
        anchorOffset: Int = 0
    ) -> [LookupResult] {
        guard let bundle else { return [] }
        var results = Array(bundle.lookup.lookup(std.string(str), Int32(maxResults), scanLength, LookupOptions()))

        if let language {
            let titles = DictionaryManager.shared.termDictionaryTitles(for: language)
            let keys = Set(titles.map(Self.dictionaryKey))
            let filtered = results.filter { result in
                for glossary in result.term.glossaries
                where keys.contains(Self.dictionaryKey(String(glossary.dict_name))) {
                    return true
                }
                return false
            }
            // a profile with no dictionary of its family must still answer rather than swallow the
            // tap: falling back to the unfiltered set is what keeps a popup on screen
            if !filtered.isEmpty {
                results = filtered
            }
        }

        if anchorOffset > 0 {
            let covering = results.filter { String($0.matched).count > anchorOffset }
            if !covering.isEmpty {
                results = covering
            }
        }

        // the filters only drop results, so the surviving ones keep the order applied here
        return Self.regroupByDictionary(results)
    }

    /// Re-orders results so the dictionaries appear in the order the user put them in.
    ///
    /// hoshidicts ranks with `std::ranges::partial_sort` and a comparator that knows nothing about
    /// which dictionary a result came from, so the order the term banks were registered in does not
    /// survive to here and a reordered dictionary list does not move the popup. This puts the grouping
    /// back: the group key is the dictionary title of a result's first glossary, the groups follow
    /// each dictionary's position in `DictionaryManager.termDictionaries`, and inside a group the
    /// engine's order is left alone because that is what ranks the best match for that dictionary.
    ///
    /// A result whose title is not installed any more sorts after every installed dictionary while
    /// keeping the engine's relative order among such results, and a result with no glossaries at all
    /// sorts after everything, next to those.
    private static func regroupByDictionary(_ results: [LookupResult]) -> [LookupResult] {
        let dictionaries = DictionaryManager.shared.termDictionaries
        var position: [String: Int] = [:]
        for (index, dictionary) in dictionaries.enumerated() where position[dictionary.index.title] == nil {
            position[dictionary.index.title] = index
        }
        // strictly after every index above, so an uninstalled title never sorts between two installed ones
        let unknown = dictionaries.count

        var groups: [String: [LookupResult]] = [:]
        var titles: [String] = []
        var keyless: [LookupResult] = []
        for result in results {
            guard let title = firstGlossaryTitle(of: result) else {
                keyless.append(result)
                continue
            }
            if groups[title] == nil {
                titles.append(title)
            }
            groups[title, default: []].append(result)
        }

        // ties keep first-seen order, which is the engine's order for titles that share a rank
        let ranked = titles.enumerated().sorted { lhs, rhs in
            let left = position[lhs.element] ?? unknown
            let right = position[rhs.element] ?? unknown
            return left == right ? lhs.offset < rhs.offset : left < right
        }

        var ordered: [LookupResult] = []
        ordered.reserveCapacity(results.count)
        for (_, title) in ranked {
            ordered.append(contentsOf: groups[title] ?? [])
        }
        ordered.append(contentsOf: keyless)
        return ordered
    }

    /// A stable key for matching a glossary's dictionary name against an installed title.
    ///
    /// Catalogue titles carry a release date in brackets that some dictionaries do not repeat in
    /// their glossary names, so the bracketed suffix is cut before comparing, and case and stray
    /// whitespace are ignored.
    private static func dictionaryKey(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let bracket = trimmed.firstIndex(of: "[") else { return trimmed }
        return String(trimmed[trimmed.startIndex..<bracket]).trimmingCharacters(in: .whitespaces)
    }

    /// The title of the dictionary that owns a result, which is the dictionary of its first glossary.
    private static func firstGlossaryTitle(of result: LookupResult) -> String? {
        for glossary in result.term.glossaries {
            return String(glossary.dict_name)
        }
        return nil
    }

    func queryKanji(_ kanji: String) -> [String: Any]? {
        guard let bundle else { return nil }
        let result = bundle.dictQuery.query_kanji(std.string(kanji))
        var entries: [[String: Any]] = []
        for entry in result.entries {
            var meanings: [String] = []
            for definition in entry.definitions {
                meanings.append(String(definition))
            }
            entries.append([
                "dictName": String(entry.dict_name),
                "onyomi": String(entry.onyomi),
                "kunyomi": String(entry.kunyomi),
                "meanings": meanings
            ])
        }
        guard !entries.isEmpty else { return nil }
        return [
            "character": String(result.character),
            "entries": entries
        ]
    }

    func getStyles() -> [DictionaryStyle] {
        guard let bundle else { return [] }
        return Array(bundle.dictQuery.get_styles())
    }

    func withMediaFile<T>(dictName: String, mediaPath: String, _ body: (Data) -> T) -> T {
        guard let bundle else { return body(Data()) }
        let view = bundle.dictQuery.get_media_file_view(std.string(dictName), std.string(mediaPath))
        let size = Int(view.size)
        guard size > 0, let ptr = UnsafeMutableRawPointer(mutating: view.data) else {
            return body(Data())
        }
        let data = Data(bytesNoCopy: ptr, count: size, deallocator: .none)
        return body(data)
    }

    func getMediaFile(dictName: String, mediaPath: String) -> Data {
        withMediaFile(dictName: dictName, mediaPath: mediaPath) { Data($0) }
    }
}

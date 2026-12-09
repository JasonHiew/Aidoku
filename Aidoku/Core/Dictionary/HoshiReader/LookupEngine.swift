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
    /// - Parameter language: when non-nil and `titles` is nil, only the results that have a
    ///   glossary from a dictionary tagged with that language survive, and a result with no
    ///   glossaries at all is dropped.
    /// - Parameter titles: the dictionary titles a profile allows. When non-nil and non-empty, only
    ///   results with a glossary from one of those titles survive; an empty set falls through to the
    ///   language filter, so a profile with nothing switched on cannot kill the screen.
    ///   This is what makes a profile eager about its own dictionaries instead of its language
    ///   family. The query itself is never rebuilt per lookup, because that re-reads every term
    ///   bank. `nil` keeps the language-family or unfiltered behaviour.
    ///
    /// Either way the survivors are re-grouped to follow the dictionary list; see
    /// `regroupByDictionary(_:)`.
    func lookup(
        _ str: String,
        maxResults: Int = 16,
        scanLength: Int = 16,
        language: DictionarySettings.LookupLanguage? = nil,
        titles: Set<String>? = nil
    ) -> [LookupResult] {
        finish(
            rawLookup(str, maxResults: maxResults, scanLength: scanLength),
            language: language,
            titles: titles
        )
    }

    /// Looks a tapped character up so that a word it sits inside is found.
    ///
    /// hoshidicts resolves the longest **prefix** of the string it is given and never looks past the
    /// end of it, so a string starting at the tapped character cannot match 经济 when the tap was on
    /// 济. The engine is therefore called once per start position within `lookback` characters before
    /// the tap, and a match only counts when its length reaches past that character. The match that
    /// ends furthest past the tap leads, which is the word the tap was inside.
    ///
    /// - Parameters:
    ///   - window: the recognised text around the tap, at least `anchor + 1` characters.
    ///   - anchor: the index of the tapped character inside `window`.
    func lookupCovering(
        _ window: String,
        anchor: Int,
        maxResults: Int = 16,
        scanLength: Int = 16,
        language: DictionarySettings.LookupLanguage? = nil,
        titles: Set<String>? = nil,
        lookback: Int = 4
    ) -> [LookupResult] {
        let characters = Array(window)
        // anchor 0 means the tap was the first character of the window, which is the common case in
        // a screenshot: the word still starts there, so the same covering rule decides it
        guard anchor >= 0, anchor < characters.count else {
            return lookup(
                window,
                maxResults: maxResults,
                scanLength: scanLength,
                language: language,
                titles: titles
            )
        }

        // A compound only counts when a dictionary that may answer provides it. Filtering after the
        // ranking would let a compound from an excluded dictionary crowd out the one-character
        // fallback from a dictionary that is allowed, which is how a Chinese tap inside a word that
        // only JMdict covers came back empty with a profile active.
        let allowed = allowedKeys(language: language, titles: titles)

        func collect(keys: Set<String>?) -> [String: (start: Int, length: Int, result: LookupResult)] {
            var best: [String: (start: Int, length: Int, result: LookupResult)] = [:]
            for start in max(0, anchor - lookback)...anchor {
                let suffix = String(characters[start...])
                let skipped = anchor - start
                for result in rawLookup(suffix, maxResults: maxResults, scanLength: scanLength) {
                    guard matches(result, keys: keys) else { continue }
                    // a match has to reach past the tapped character to be the word that was touched
                    let matchedLength = String(result.matched).count
                    guard matchedLength > skipped else { continue }
                    let key = String(result.term.expression) + "\u{1}" + String(result.term.reading)
                    if let existing = best[key] {
                        let better = start > existing.start
                            || (start == existing.start && matchedLength > existing.length)
                        guard better else { continue }
                    }
                    best[key] = (start, matchedLength, result)
                }
            }
            return best
        }

        var best = collect(keys: allowed)
        if best.isEmpty, allowed != nil {
            // nothing the profile allows answers this tap, so show the unfiltered set rather than
            // swallowing the tap: an empty screen reads as a broken lookup, not as a strict profile
            best = collect(keys: nil)
        }

        // A one-character match is what the old behaviour fell back to, so it only stands when no
        // real word covers the tap. Among real words the one that ends furthest past the tap wins,
        // because that is the word the tap sits inside: 日本人 beats 本人 for a tap on 本 even though
        // 本人 starts closer to it.
        let coveringWords = best.values.filter { $0.length > 1 }
        let candidates = coveringWords.isEmpty ? Array(best.values) : Array(coveringWords)
        let ordered = candidates.sorted { lhs, rhs in
            let lhsEnd = lhs.start + lhs.length
            let rhsEnd = rhs.start + rhs.length
            if lhsEnd != rhsEnd {
                return lhsEnd > rhsEnd
            }
            if lhs.length != rhs.length {
                return lhs.length > rhs.length
            }
            return lhs.start > rhs.start
        }
        return Self.pinWinner(ordered.prefix(maxResults).map(\.result))
    }

    private func rawLookup(_ str: String, maxResults: Int, scanLength: Int) -> [LookupResult] {
        guard let bundle else { return [] }
        return Array(bundle.lookup.lookup(std.string(str), Int32(maxResults), scanLength, LookupOptions()))
    }

    /// The language filter and the dictionary-order regrouping the plain lookup ends with.
    ///
    /// A filter that keeps nothing falls back to the unfiltered set, because a popup on screen is
    /// better than a tap that appears to do nothing.
    private func finish(
        _ results: [LookupResult],
        language: DictionarySettings.LookupLanguage?,
        titles: Set<String>?
    ) -> [LookupResult] {
        // the reader passes neither, and keeps the engine's own ranking and order
        guard let keys = allowedKeys(language: language, titles: titles) else {
            return results
        }
        let filtered = results.filter { matches($0, keys: keys) }
        // an empty key set is a profile with every dictionary switched off and on purpose answers
        // with nothing; a non-empty set that matches nothing is a stale profile and keeps the popup
        if filtered.isEmpty, !keys.isEmpty {
            return Self.regroupByDictionary(results)
        }
        return Self.regroupByDictionary(filtered)
    }

    /// The dictionary keys a lookup may answer from, or `nil` for no filter.
    ///
    /// A profile's titles go stale when a dictionary is deleted or renamed, so they are intersected
    /// with the installed titles first: a profile whose dictionaries are all gone falls back to its
    /// language family instead of answering with nothing.
    func allowedKeys(
        language: DictionarySettings.LookupLanguage?,
        titles: Set<String>?
    ) -> Set<String>? {
        if let titles {
            // empty is a choice, not a missing seed: the profile answers with nothing
            guard !titles.isEmpty else { return [] }
            let installed = Set(
                DictionaryManager.shared.termDictionaries.map { Self.dictionaryKey($0.index.title) }
            )
            let keys = Set(titles.map(Self.dictionaryKey)).intersection(installed)
            if !keys.isEmpty {
                return keys
            }
        }
        guard let language else { return nil }
        let family = DictionaryManager.shared.termDictionaryTitles(for: language)
        let keys = Set(family.map(Self.dictionaryKey))
        return keys.isEmpty ? nil : keys
    }

    private func matches(_ result: LookupResult, keys: Set<String>?) -> Bool {
        guard let keys else { return true }
        for glossary in result.term.glossaries
        where keys.contains(Self.dictionaryKey(String(glossary.dict_name))) {
            return true
        }
        return false
    }

    /// Regroups the chosen entries into dictionary order but keeps the covering winner at the front.
    ///
    /// The popup, the cloze and the highlight all read the first entry as the word that was tapped,
    /// so letting the regroup move a different word ahead of it would show the right popup for the
    /// wrong word.
    private static func pinWinner(_ chosen: [LookupResult]) -> [LookupResult] {
        let grouped = regroupByDictionary(chosen)
        guard
            let winner = chosen.first,
            let index = grouped.firstIndex(where: { sameEntry($0, winner) }),
            index > 0
        else {
            return grouped
        }
        var ordered = grouped
        ordered.insert(ordered.remove(at: index), at: 0)
        return ordered
    }

    private static func sameEntry(_ lhs: LookupResult, _ rhs: LookupResult) -> Bool {
        String(lhs.term.expression) == String(rhs.term.expression)
            && String(lhs.term.reading) == String(rhs.term.reading)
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
        for (index, dictionary) in dictionaries.enumerated() {
            let key = Self.dictionaryKey(dictionary.index.title)
            if position[key] == nil {
                position[key] = index
            }
        }
        // strictly after every index above, so an uninstalled title never sorts between two installed ones
        let unknown = dictionaries.count

        var groups: [String: [LookupResult]] = [:]
        var keys: [String] = []
        var keyless: [LookupResult] = []
        for result in results {
            guard let title = firstGlossaryTitle(of: result) else {
                keyless.append(result)
                continue
            }
            let key = Self.dictionaryKey(title)
            if groups[key] == nil {
                keys.append(key)
            }
            groups[key, default: []].append(result)
        }

        // ties keep first-seen order, which is the engine's order for titles that share a rank
        let ranked = keys.enumerated().sorted { lhs, rhs in
            let left = position[lhs.element] ?? unknown
            let right = position[rhs.element] ?? unknown
            return left == right ? lhs.offset < rhs.offset : left < right
        }

        var ordered: [LookupResult] = []
        ordered.reserveCapacity(results.count)
        for (_, key) in ranked {
            ordered.append(contentsOf: groups[key] ?? [])
        }
        ordered.append(contentsOf: keyless)
        return ordered
    }

    /// A stable key for matching a glossary's dictionary name against an installed title.
    ///
    /// Catalogue titles carry a release date in brackets that some dictionaries do not repeat in
    /// their glossary names, so the bracketed suffix is cut before comparing, and case and stray
    /// whitespace are ignored.
    static func dictionaryKey(_ name: String) -> String {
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

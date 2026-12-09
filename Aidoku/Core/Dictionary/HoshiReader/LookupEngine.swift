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
    /// the tap, and a match only counts when its length reaches past that character. The longest
    /// covering match leads, which is the enclosing word.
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

        // (start, length) decides the order: a word that begins closest to the tap without passing
        // it is the one the tap was inside, and among words at the same start the longest wins
        var best: [String: (start: Int, length: Int, result: LookupResult)] = [:]
        for start in max(0, anchor - lookback)...anchor {
            let suffix = String(characters[start...])
            let skipped = anchor - start
            for result in rawLookup(suffix, maxResults: maxResults, scanLength: scanLength) {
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

        // A one-character match is what the old behaviour fell back to, so it only stands when no
        // real word covers the tap. Among real words the one whose start is closest to the tap wins,
        // and at the same start the longer one does.
        let coveringWords = best.values.filter { $0.length > 1 }
        let candidates = coveringWords.isEmpty ? Array(best.values) : Array(coveringWords)
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.start != rhs.start {
                return lhs.start > rhs.start
            }
            return lhs.length > rhs.length
        }
        return finish(ordered.prefix(maxResults).map(\.result), language: language, titles: titles)
    }

    private func rawLookup(_ str: String, maxResults: Int, scanLength: Int) -> [LookupResult] {
        guard let bundle else { return [] }
        return Array(bundle.lookup.lookup(std.string(str), Int32(maxResults), scanLength, LookupOptions()))
    }

    /// The language filter and the dictionary-order regrouping every lookup ends with.
    private func finish(
        _ results: [LookupResult],
        language: DictionarySettings.LookupLanguage?,
        titles: Set<String>?
    ) -> [LookupResult] {
        var results = results

        // an empty selection falls back to the language family rather than answering with nothing:
        // a profile seeded before any dictionary was installed would otherwise leave the lookup
        // screen dead, which reads as a bug rather than as an empty selection
        if let titles, !titles.isEmpty {
            let keys = Set(titles.map(Self.dictionaryKey))
            results = results.filter { result in
                for glossary in result.term.glossaries
                where keys.contains(Self.dictionaryKey(String(glossary.dict_name))) {
                    return true
                }
                return false
            }
        } else if let language {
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

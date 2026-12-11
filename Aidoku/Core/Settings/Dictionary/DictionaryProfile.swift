//
//  DictionaryProfile.swift
//  Aidoku
//
//  Created by Hermes on 12/9/26.
//

import Foundation
import Observation

/// A named set of term dictionaries plus the language lookups made with it use.
///
/// The titles are `DictionaryInfo.index.title` exactly as installed. A dictionary update that
/// changes the title therefore drops out of the profile until it is switched on again.
struct DictionaryProfile: Identifiable, Equatable, Codable {
    var id: UUID
    var name: String
    var language: DictionarySettings.LookupLanguage
    var titles: [String]
    /// Whether `titles` has ever been filled. Optional so profiles stored before this existed still
    /// decode, and `nil` means "not filled yet", which is what an empty profile from an older build
    /// is. Once true, the profile is left alone: an empty selection is a choice, not a missing seed.
    var titlesSeeded: Bool?
}

@available(iOS 18.0, *)
@Observable
@MainActor
final class DictionaryProfileStore {
    static let shared = DictionaryProfileStore()

    private static let profilesKey = "Dictionary.profiles"
    private static let activeKey = "Dictionary.activeProfile"

    private(set) var profiles: [DictionaryProfile]

    var activeID: UUID {
        didSet {
            guard activeID != oldValue else { return }
            Self.writeActiveID(activeID)
        }
    }

    var active: DictionaryProfile? {
        profile(id: activeID)
    }

    private init() {
        let stored = Self.readProfiles()
        if stored.isEmpty {
            let seeded = Self.seedProfiles()
            profiles = seeded
            let language = AppSettings.dictionary.lookupLanguage.get()
            activeID = (seeded.first { $0.language == language } ?? seeded[0]).id
            Self.writeProfiles(seeded)
            Self.writeActiveID(activeID)
        } else {
            profiles = stored
            activeID = Self.resolvedActiveID(for: stored)
            Self.writeActiveID(activeID)
        }
    }

    func profile(id: UUID) -> DictionaryProfile? {
        profiles.first { $0.id == id }
    }

    /// Titles of the installed dictionaries that are really in `language`'s family.
    ///
    /// Unlike `DictionaryManager.termDictionaryTitles(for:)` this does not treat an untagged
    /// dictionary as Japanese: that assumption is what put a Chinese dictionary in the Japanese
    /// profile, and nothing later took it back out.
    static func familyTitles(for language: DictionarySettings.LookupLanguage) -> [String] {
        let manager = DictionaryManager.shared
        return manager.termDictionaries
            .filter { dictionary in
                guard let resolved = manager.resolvedLanguage(for: dictionary) else { return false }
                return resolved.family == language.family
            }
            .map { $0.index.title }
            .sorted()
    }

    /// Moves a dictionary between profiles after its language is changed: out of the profiles whose
    /// family no longer matches, and into the ones whose family does.
    func reconcile(title: String, language: DictionarySettings.LookupLanguage?) {
        var updated = profiles
        var changed = false
        for index in updated.indices {
            let sameFamily = language.map { updated[index].language.family == $0.family } ?? false
            let contains = updated[index].titles.contains(title)
            if sameFamily, !contains {
                updated[index].titles.append(title)
                updated[index].titles.sort()
                changed = true
            } else if !sameFamily, contains {
                updated[index].titles.removeAll { $0 == title }
                changed = true
            }
        }
        guard changed else { return }
        profiles = updated
        saveProfiles()
    }

    /// One-time repair for profiles seeded while an untagged dictionary counted as Japanese, or
    /// retagged after the title had been saved. A title whose dictionary is gone, or is really in
    /// another family, is dropped. Deliberate cross-family picks are lost once; the editor can add
    /// them back.
    func repairSeededFamiliesIfNeeded() {
        let key = "Dictionary.profileFamilyRepair"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let manager = DictionaryManager.shared
        let dictionaries = manager.termDictionaries
        // wait for the dictionaries to load: an empty list would look like "every title is gone"
        guard !dictionaries.isEmpty else { return }
        UserDefaults.standard.set(true, forKey: key)

        var resolved: [String: DictionarySettings.LookupLanguage] = [:]
        for dictionary in dictionaries {
            guard let language = manager.resolvedLanguage(for: dictionary) else { continue }
            resolved[LookupEngine.dictionaryKey(dictionary.index.title)] = language
        }

        var updated = profiles
        var changed = false
        for index in updated.indices {
            let family = updated[index].language.family
            let kept = updated[index].titles.filter { title in
                guard let language = resolved[LookupEngine.dictionaryKey(title)] else { return false }
                return language.family == family
            }
            if kept.count != updated[index].titles.count {
                updated[index].titles = kept
                changed = true
            }
        }
        guard changed else { return }
        profiles = updated
        saveProfiles()
    }

    /// Creates a profile with the dictionaries that currently answer for `language`, so it works
    /// before the editor has been opened.
    @discardableResult
    func add(name: String, language: DictionarySettings.LookupLanguage) -> DictionaryProfile {
        let titles = Self.familyTitles(for: language)
        let profile = DictionaryProfile(
            id: UUID(),
            name: name,
            language: language,
            titles: titles,
            titlesSeeded: !titles.isEmpty
        )
        profiles.append(profile)
        saveProfiles()
        return profile
    }

    func update(_ profile: DictionaryProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        saveProfiles()
        // the active profile is what the reader, OCR and the popup hand-off follow; keep the shared
        // language setting in step when its tag changes in the editor
        if profile.id == activeID {
            AppSettings.dictionary.lookupLanguage.set(profile.language)
        }
    }

    /// Removes a profile unless it is the only one left, and moves the active id off a deleted one.
    func delete(id: UUID) {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let wasActive = profiles[index].id == activeID
        profiles.remove(at: index)
        saveProfiles()
        if wasActive, let first = profiles.first {
            setActive(id: first.id)
        }
    }

    /// Makes `id` the profile lookups use, and writes its language to the shared setting so every
    /// host that still reads the setting follows the profile too.
    func setActive(id: UUID) {
        guard let profile = profile(id: id) else { return }
        activeID = profile.id
        AppSettings.dictionary.lookupLanguage.set(profile.language)
    }

    /// Adds a dictionary the user just installed to the profiles of its own language, so a catalogue
    /// download answers straight away instead of looking like it did nothing.
    func adopt(downloadURL: String, language: DictionarySettings.LookupLanguage?) {
        guard
            let installed = DictionaryManager.shared.termDictionaries.first(
                where: { $0.index.downloadUrl == downloadURL }
            )
        else {
            return
        }
        let title = installed.index.title
        var updated = profiles
        var changed = false
        guard let language else { return }
        for index in updated.indices where updated[index].language.family == language.family {
            guard !updated[index].titles.contains(title) else { continue }
            updated[index].titles.append(title)
            updated[index].titles.sort()
            updated[index].titlesSeeded = true
            changed = true
        }
        guard changed else { return }
        profiles = updated
        saveProfiles()
    }

    /// Gives profiles that were created before any dictionary was installed the family titles that
    /// exist now. A profile that already lists a dictionary keeps its selection, so a deliberate
    /// subset is never widened.
    func fillEmptyProfiles() {
        var updated = profiles
        var changed = false
        for index in updated.indices where updated[index].titlesSeeded != true {
            let titles = Self.familyTitles(for: updated[index].language)
            guard !titles.isEmpty else { continue }
            updated[index].titles = titles
            updated[index].titlesSeeded = true
            changed = true
        }
        guard changed else { return }
        profiles = updated
        saveProfiles()
    }

    private func saveProfiles() {
        Self.writeProfiles(profiles)
    }

    private static func resolvedActiveID(for profiles: [DictionaryProfile]) -> UUID {
        if
            let raw = UserDefaults.standard.string(forKey: activeKey),
            let storedID = UUID(uuidString: raw),
            profiles.contains(where: { $0.id == storedID })
        {
            return storedID
        }
        let language = AppSettings.dictionary.lookupLanguage.get()
        return (profiles.first { $0.language == language } ?? profiles[0]).id
    }

    private static func seedProfiles() -> [DictionaryProfile] {
        [
            ("Japanese", DictionarySettings.LookupLanguage.japanese),
            ("简体中文", DictionarySettings.LookupLanguage.simplifiedChinese),
            ("繁體中文", DictionarySettings.LookupLanguage.traditionalChinese)
        ].map { name, language in
            let titles = Self.familyTitles(for: language)
            return DictionaryProfile(
                id: UUID(),
                name: name,
                language: language,
                titles: titles,
                titlesSeeded: !titles.isEmpty
            )
        }
    }

    private static func readProfiles() -> [DictionaryProfile] {
        guard
            let data = UserDefaults.standard.data(forKey: profilesKey),
            let profiles = try? JSONDecoder().decode([DictionaryProfile].self, from: data)
        else {
            return []
        }
        return profiles
    }

    private static func writeProfiles(_ profiles: [DictionaryProfile]) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        UserDefaults.standard.set(data, forKey: profilesKey)
    }

    private static func writeActiveID(_ id: UUID) {
        UserDefaults.standard.set(id.uuidString, forKey: activeKey)
    }
}

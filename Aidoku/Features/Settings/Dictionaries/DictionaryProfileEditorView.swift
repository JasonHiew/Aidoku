//
//  DictionaryProfileEditorView.swift
//  Aidoku
//
//  Created by Hermes on 12/9/26.
//

import SwiftUI

/// Edits one dictionary profile: its name, the language lookups use, and the exact term
/// dictionaries that may answer.
///
/// Every edit is written through to `DictionaryProfileStore`, so there is no save button and the
/// list behind this screen is already current when it is popped.
@available(iOS 18.0, *)
struct DictionaryProfileEditorView: View {
    let profileID: UUID

    @State private var profileStore = DictionaryProfileStore.shared
    @State private var dictionaryManager = DictionaryManager.shared

    @State private var name = ""
    @State private var language: DictionarySettings.LookupLanguage = .japanese
    @State private var titles: Set<String> = []
    @State private var isLoaded = false

    var body: some View {
        Form {
            Section {
                TextField(NSLocalizedString("PROFILE_NAME"), text: $name)
                Picker(NSLocalizedString("PROFILE_LANGUAGE"), selection: $language) {
                    ForEach(DictionarySettings.LookupLanguage.allCases, id: \.self) { language in
                        Text(language.title)
                            .tag(language)
                    }
                }
            } footer: {
                Text(NSLocalizedString("PROFILE_LANGUAGE_FOOTER"))
            }

            Section {
                if profileStore.activeID == profileID {
                    Label(NSLocalizedString("PROFILE_IN_USE"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Button(NSLocalizedString("USE_THIS_PROFILE")) {
                        profileStore.setActive(id: profileID)
                    }
                }
            }

            Section {
                if orderedDictionaries.isEmpty {
                    Text(NSLocalizedString("NO_PROFILE_DICTIONARIES"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(orderedDictionaries) { dictionary in
                        toggleRow(for: dictionary)
                    }
                    if titles.isEmpty {
                        Text(NSLocalizedString("NO_PROFILE_DICTIONARIES"))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(NSLocalizedString("PROFILE_DICTIONARIES"))
            } footer: {
                Text(NSLocalizedString("PROFILE_FOOTER"))
            }
        }
        .navigationTitle(name.isEmpty ? NSLocalizedString("PROFILE") : name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            load()
        }
        .onChange(of: name) { _, _ in
            save()
        }
        .onChange(of: language) { _, _ in
            // only the tag changes; the selected titles stay exactly as they were
            save()
        }
        .onChange(of: titles) { _, _ in
            save()
        }
    }

    /// Every installed term dictionary, with the ones that match the profile's language family
    /// first. The rest stay available, because the profile is allowed to cross families.
    private var orderedDictionaries: [DictionaryInfo] {
        let family = language.family
        return dictionaryManager.termDictionaries.enumerated()
            .sorted { lhs, rhs in
                let leftMatches = language(of: lhs.element)?.family == family
                let rightMatches = language(of: rhs.element)?.family == family
                if leftMatches != rightMatches {
                    return leftMatches
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func toggleRow(for dictionary: DictionaryInfo) -> some View {
        Toggle(isOn: Binding(
            get: { titles.contains(dictionary.index.title) },
            set: { isOn in
                if isOn {
                    titles.insert(dictionary.index.title)
                } else {
                    titles.remove(dictionary.index.title)
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dictionary.index.title)
                Text(languageTitle(of: dictionary))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The dictionary's own language, or nil when it has none. No Japanese default: showing one made
    /// an untagged dictionary look tagged.
    private func language(of dictionary: DictionaryInfo) -> DictionarySettings.LookupLanguage? {
        DictionaryManager.shared.resolvedLanguage(for: dictionary)
    }

    private func languageTitle(of dictionary: DictionaryInfo) -> String {
        language(of: dictionary)?.title ?? NSLocalizedString("DICTIONARY_LANGUAGE_UNSPECIFIED")
    }

    private func load() {
        guard !isLoaded, let profile = profileStore.profile(id: profileID) else { return }
        name = profile.name
        language = profile.language
        titles = Set(profile.titles)
        isLoaded = true
    }

    private func save() {
        guard isLoaded, var profile = profileStore.profile(id: profileID) else { return }
        // an emptied name field keeps the last good name rather than saving a blank row in the list
        // and the picker; the add sheet has the same rule
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            profile.name = trimmed
        }
        profile.language = language
        profile.titles = Array(titles).sorted()
        profile.titlesSeeded = true
        profileStore.update(profile)
    }
}

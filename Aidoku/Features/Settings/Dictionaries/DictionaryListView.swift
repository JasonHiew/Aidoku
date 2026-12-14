//
//  DictionaryListView.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 7/11/26.
//

import CHoshiDicts
import SafariServices
import SwiftUI
import UniformTypeIdentifiers

private struct SelectedDictionary: Identifiable {
    let info: DictionaryInfo
    let index: IndexSet
    let type: DictionaryType

    var id: UUID { info.id }
}

/// What a catalogue row is doing, so the row can replace its Download button with a spinner.
private enum CatalogDownloadState: Equatable {
    case downloading
    case importing
}

@available(iOS 18.0, *)
struct DictionaryListView: View {
    @State private var dictionaryManager = DictionaryManager.shared

    @State private var selectedDictionaryInfo: SelectedDictionary?
    @State private var importing = false
    @State private var showSafari = false
    @State private var showGetDictionaries = false

    /// Catalogue downloads in flight, keyed by entry id, and the temp zips still being imported.
    @State private var catalogDownloads: [String: CatalogDownloadState] = [:]
    @State private var catalogTempFiles: [String: URL] = [:]
    @State private var catalogFailures: [String: String] = [:]

    @StateObject private var dismissedInfo = UserDefaultsBool(key: AppSettings.flags.dismissedDictionaryInfo.key)

    @State private var profileStore = DictionaryProfileStore.shared
    @State private var showingAddProfile = false
    @State private var addProfileName = ""
    @State private var addProfileLanguage: DictionarySettings.LookupLanguage = .japanese
    @State private var pendingProfileID: UUID?

    var body: some View {
        List {
            Section {
                ForEach(profileStore.profiles) { profile in
                    let isActive = profile.id == profileStore.activeID
                    // the Wi-Fi settings pattern: the row is the switch, the info button is the
                    // editor. No NavigationLink sits in the row, so the list draws no disclosure
                    // chevron and there is no second chevron in the middle of it.
                    HStack(spacing: 12) {
                        Button {
                            profileStore.setActive(id: profile.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .foregroundStyle(.primary)
                                    Text(profile.language.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isActive {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                        .fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isActive ? .isSelected : [])

                        Button {
                            pendingProfileID = profile.id
                        } label: {
                            Image(systemName: "info.circle")
                                .imageScale(.large)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("EDIT"))
                    }
                    .swipeActions(edge: .trailing) {
                        // the store refuses the last profile, so do not offer the action for it
                        if profileStore.profiles.count > 1 {
                            Button(role: .destructive) {
                                profileStore.delete(id: profile.id)
                            } label: {
                                Label(NSLocalizedString("DELETE_PROFILE"), systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Text(NSLocalizedString("PROFILES"))
            } footer: {
                Text(NSLocalizedString("PROFILES_FOOTER"))
            }

            if !dismissedInfo.value {
                aboutSection
            }

            Section {
                Button(NSLocalizedString("GET_RECOMMENDED_DICTIONARIES")) {
                    showGetDictionaries = true
                }
            }

            // the built-in Chinese offer, above the installed dictionaries; entries disappear from it
            // once their zip has been imported
            let catalogEntries = DictionaryCatalog.chineseDictionaries.filter {
                !DictionaryCatalog.isInstalled($0, in: dictionaryManager.termDictionaries)
            }
            if !catalogEntries.isEmpty {
                Section {
                    ForEach(catalogEntries) { entry in
                        catalogRow(entry)
                    }
                } header: {
                    Text(NSLocalizedString("CHINESE_DICTIONARIES"))
                } footer: {
                    Text(NSLocalizedString("CHINESE_DICTIONARIES_NOTE"))
                }
            }

            if !dictionaryManager.updatableDictionaries.isEmpty {
                Section {
                    SettingView(setting: .init(
                        key: AppSettings.dictionary.updateInterval.key,
                        title: NSLocalizedString("UPDATE_INTERVAL"),
                        value: .select(.init(
                            values: DictionarySettings.UpdateInterval.allCases.map { $0.rawValue },
                            titles: DictionarySettings.UpdateInterval.allCases.map { $0.title }
                        )),
                    ))
                    Button(NSLocalizedString("UPDATE_NOW")) {
                        DictionaryManager.shared.updateDictionaries()
                    }
                } header: {
                    Text(NSLocalizedString("DICTIONARY_UPDATES"))
                } footer: {
                    let progressView = ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.6)
                        .padding(.vertical, -2)

                    let date = AppSettings.dictionary.lastUpdate.get()
                    if date > Date.distantPast {
                        HStack(spacing: 4) {
                            Text(String(format: NSLocalizedString("LAST_UPDATED_%@"), date.formatted(.relative(presentation: .named))))
                            if dictionaryManager.isUpdating {
                                progressView
                            }
                        }
                    } else if dictionaryManager.isUpdating {
                        progressView
                    }
                }
            }

            let items = [
                (DictionaryType.term, dictionaryManager.termDictionaries),
                (DictionaryType.frequency, dictionaryManager.frequencyDictionaries),
                (DictionaryType.pitch, dictionaryManager.pitchDictionaries),
                (DictionaryType.kanji, dictionaryManager.kanjiDictionaries)
            ]
            ForEach(items, id: \.0) { type, dictionaries in
                if !dictionaries.isEmpty {
                    Section {
                        ForEach(Array(dictionaries.enumerated()), id: \.element.id) { offset, dict in
                            dictRow(dict, index: .init(integer: offset), type: type)
                        }
                        .onDelete { offsets in delete(offsets: offsets, type: type) }
                        .onMove { from, to in move(from: from, to: to, type: type) }
                    } header: {
                        Text(type.sectionTitle)
                    } footer: {
                        // one order, no per-language override: a profile only filters this list
                        if type == .term {
                            Text(NSLocalizedString("TERM_DICTIONARIES_ORDER_NOTE"))
                        }
                    }
                }
            }
        }
        .navigationTitle(NSLocalizedString("DICTIONARIES"))
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showAddProfilePrompt()
                    } label: {
                        Label(NSLocalizedString("ADD_PROFILE"), systemImage: "person.crop.circle.badge.plus")
                    }
                    Button {
                        importing = true
                    } label: {
                        Label(NSLocalizedString("IMPORT_DICTIONARY"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(dictionaryManager.isImporting || dictionaryManager.isUpdating)
                } label: {
                    Image(systemName: "plus")
                }
                // the rows above are reorderable; this is the only way to enter edit mode
                EditButton()
            }
        }
        .overlay {
            if dictionaryManager.isImporting {
                ProgressView(NSLocalizedString("IMPORTING_DICTIONARY"))
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .sheet(isPresented: $showingAddProfile) {
            addProfileSheet
        }
        // the settings tab hosts this list inside a UIKit navigation controller, where
        // `navigationDestination(item:)` is ignored because there is no SwiftUI NavigationStack, so
        // the editor is pushed by an activation link, the way the other settings pages do it
        .background(
            NavigationLink(
                isActive: Binding(
                    get: { pendingProfileID != nil },
                    set: { isActive in
                        if !isActive {
                            pendingProfileID = nil
                        }
                    }
                ),
                destination: {
                    if let pendingProfileID {
                        DictionaryProfileEditorView(profileID: pendingProfileID)
                    }
                },
                label: { EmptyView() }
            )
            .hidden()
        )
        .onAppear {
            // profiles seeded while an untagged dictionary counted as Japanese need one repair, then
            // a profile seeded before the first dictionary was installed gets its titles
            profileStore.repairSeededFamiliesIfNeeded()
            profileStore.fillEmptyProfiles()
        }
        .sheet(isPresented: $importing) {
            DocumentPickerView(
                allowedContentTypes: [UTType.zip],
                allowsMultipleSelection: true
            ) { urls in
                importing = false
                guard !urls.isEmpty else { return }
                importDictionaries(urls: urls)
            }
        }
        .sheet(isPresented: $showSafari) {
            SafariView(url: .constant(URL(string: "https://yomitan.wiki/dictionaries/")))
        }
        .alert(NSLocalizedString("IMPORT_ERROR"), isPresented: $dictionaryManager.shouldShowError) {
            Button(NSLocalizedString("OK"), role: .cancel) {}
        } message: {
            Text(verbatim: dictionaryManager.errorMessage)
        }
        .sheet(item: $selectedDictionaryInfo) { dict in
            DictionaryInfoView(dictionary: dict)
        }
        .sheet(isPresented: $showGetDictionaries) {
            DictionaryRecommendedListView()
        }
        .onChange(of: dictionaryManager.isImporting) { _, isImporting in
            // `importDictionary` returns while its detached import is still running, so the row state
            // and the temp zip are cleaned up when the manager reports the import finished
            if !isImporting {
                // a profile seeded before the first dictionary was installed has no titles yet
                profileStore.fillEmptyProfiles()
                finishCatalogImports()
            }
        }
    }

    private var addProfileSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(NSLocalizedString("PROFILE_NAME"), text: $addProfileName)
                    Picker(NSLocalizedString("PROFILE_LANGUAGE"), selection: $addProfileLanguage) {
                        ForEach(DictionarySettings.LookupLanguage.allCases, id: \.self) { language in
                            Text(language.title)
                                .tag(language)
                        }
                    }
                } footer: {
                    Text(NSLocalizedString("PROFILE_NEW_FOOTER"))
                }
            }
            .navigationTitle(NSLocalizedString("ADD_PROFILE"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("CANCEL")) {
                        closeAddProfilePrompt()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("ADD")) {
                        createProfile()
                    }
                    .disabled(addProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func showAddProfilePrompt() {
        addProfileName = ""
        addProfileLanguage = profileStore.active?.language ?? .japanese
        showingAddProfile = true
    }

    private func closeAddProfilePrompt() {
        showingAddProfile = false
        addProfileName = ""
    }

    private func createProfile() {
        let name = addProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let profile = profileStore.add(name: name, language: addProfileLanguage)
        showingAddProfile = false
        addProfileName = ""
        pendingProfileID = profile.id
    }

    var aboutSection: some View {
        ZStack(alignment: .topTrailing) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: "character.book.closed")
                    .font(.title)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(NSLocalizedString("ABOUT_DICTIONARIES"))
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                    Text(NSLocalizedString("ABOUT_DICTIONARIES_TEXT"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    Button {
                        showSafari = true
                    } label: {
                        Text(NSLocalizedString("LEARN_MORE"))
                            .padding(.vertical, 5)
                            .padding(.horizontal, 11)
                            .background(Capsule().fill(.tint.opacity(0.1)))
                    }
                    .buttonStyle(.borderless)
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation {
                    dismissedInfo.value = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14).weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(Circle().fill(Color(uiColor: .tertiarySystemFill)))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            .offset(x: 8, y: -8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }

    func dictRow(_ dict: DictionaryInfo, index: IndexSet, type: DictionaryType) -> some View {
        Toggle(isOn: Binding(
            get: { dict.isEnabled },
            set: { newValue in
                dictionaryManager.toggleDictionary(id: dict.id, enabled: newValue, type: type)
                notifyDictionariesChanged()
            }
        )) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dict.index.title)
                    if let language = dict.language {
                        Text(language.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    selectedDictionaryInfo = .init(info: dict, index: index, type: type)
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
            }
        }
    }

    func delete(offsets: IndexSet, type: DictionaryType) {
        dictionaryManager.deleteDictionary(indexSet: offsets, type: type)
        notifyDictionariesChanged()
    }

    func move(from source: IndexSet, to destination: Int, type: DictionaryType) {
        dictionaryManager.moveDictionary(from: source, to: destination, type: type)
        notifyDictionariesChanged()
    }

    private func notifyDictionariesChanged() {
        NotificationCenter.default.post(name: .dictionaryDictionariesChanged, object: nil)
    }

    func importDictionaries(urls: [URL]) {
        Task {
            await dictionaryManager.importDictionary(from: urls)
        }
    }

    // MARK: - Catalogue

    func catalogRow(_ entry: DictionaryCatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .foregroundStyle(.primary)
                    Text(entry.subtitle + " · " + entry.approximateSize)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(entry.licenseNote)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let state = catalogDownloads[entry.id] {
                    let label = switch state {
                        case .downloading: NSLocalizedString("DOWNLOADING_DICTIONARY")
                        case .importing: NSLocalizedString("IMPORTING_DICTIONARY")
                    }
                    ProgressView()
                        .accessibilityLabel(label)
                } else {
                    Button(NSLocalizedString("DOWNLOAD")) {
                        download(entry)
                    }
                    .buttonStyle(.borderless)
                    // one at a time: a second import would have its zip deleted by the first
                    // one's cleanup, which reads as a failed download
                    .disabled(
                        dictionaryManager.isImporting
                            || dictionaryManager.isUpdating
                            || !catalogDownloads.isEmpty
                    )
                }
            }
            if let failure = catalogFailures[entry.id] {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 2)
    }

    /// Downloads a catalogue zip into the temporary directory and hands it to the same importer the
    /// document picker uses. The file is kept until `isImporting` drops, because the importer reads it
    /// from a detached task that outlives this call.
    func download(_ entry: DictionaryCatalogEntry) {
        guard catalogDownloads[entry.id] == nil else { return }
        catalogDownloads[entry.id] = .downloading
        catalogFailures[entry.id] = nil

        Task {
            do {
                let (downloadedURL, _) = try await URLSession.shared.download(from: entry.url)
                // the importer is handed a zip path; a download's own temp file carries no extension
                let zipURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension("zip")
                try FileManager.default.moveItem(at: downloadedURL, to: zipURL)
                catalogTempFiles[entry.id] = zipURL
                catalogDownloads[entry.id] = .importing
                await dictionaryManager.importDictionary(from: [zipURL], language: entry.language)
                // a dictionary the user just asked for joins the profiles of its language, or the
                // download looks like it did nothing on the lookup screen
                DictionaryProfileStore.shared.adopt(
                    downloadURL: entry.url.absoluteString,
                    language: entry.language
                )
                // a very fast failure can drop `isImporting` before the view sees it rise, which would
                // leave the spinner up forever; the change below is the normal path
                if !dictionaryManager.isImporting {
                    finishCatalogImports()
                }
            } catch {
                catalogDownloads[entry.id] = nil
                catalogFailures[entry.id] = error.localizedDescription
            }
        }
    }

    /// Clears the row spinners and temp zips once the manager's import finishes, and reports the
    /// entries that did not make it into the installed list.
    func finishCatalogImports() {
        for file in catalogTempFiles.values {
            try? FileManager.default.removeItem(at: file)
        }
        catalogTempFiles.removeAll()

        for id in catalogDownloads.keys where catalogDownloads[id] == .importing {
            guard let entry = DictionaryCatalog.chineseDictionaries.first(where: { $0.id == id }) else { continue }
            if !DictionaryCatalog.isInstalled(entry, in: dictionaryManager.termDictionaries) {
                catalogFailures[id] = NSLocalizedString("DICTIONARY_IMPORT_FAILED")
            }
        }
        catalogDownloads.removeAll()
    }
}

@available(iOS 18.0, *)
private struct DictionaryInfoView: View {
    let dictionary: SelectedDictionary

    @State private var dictionarySize: Int64?
    @State private var language: DictionarySettings.LookupLanguage?

    @Environment(\.dismiss) private var dismiss

    init(dictionary: SelectedDictionary) {
        self.dictionary = dictionary
        _dictionarySize = State(initialValue: nil)
        _language = State(initialValue: dictionary.info.language)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let index = dictionary.info.index
                    item(name: NSLocalizedString("REVISION"), value: index.revision)
                    if let author = index.author {
                        item(name: NSLocalizedString("AUTHOR"), value: author)
                    }
                    if let url = index.url {
                        item(name: NSLocalizedString("URL"), value: url)
                    }
                    if let description = index.description, !description.isEmpty {
                        item(name: NSLocalizedString("DESCRIPTION"), value: description)
                    }
                    if let attribution = index.attribution, !attribution.isEmpty {
                        item(name: NSLocalizedString("ATTRIBUTION"), value: attribution)
                    }
                    if let sourceLanguage = index.sourceLanguage {
                        item(name: NSLocalizedString("SOURCE_LANGUAGE"), value: sourceLanguage)
                    }
                    if let targetLanguage = index.targetLanguage {
                        item(name: NSLocalizedString("TARGET_LANGUAGE"), value: targetLanguage)
                    }
                    if let counts = index.counts {
                        if counts.terms.total > 0 {
                            item(name: NSLocalizedString("TERM_COUNT"), value: "\(counts.terms.total)")
                        }
                        if let total = counts.termMeta["total"], total > 0 {
                            item(name: NSLocalizedString("TERM_META_COUNT"), value: "\(total)")
                        }
                        if counts.kanji.total > 0 {
                            item(name: NSLocalizedString("KANJI_COUNT"), value: "\(counts.kanji.total)")
                        }
                        if let total = counts.kanjiMeta["total"], total > 0 {
                            item(name: NSLocalizedString("KANJI_META_COUNT"), value: "\(total)")
                        }
                        if counts.tagMeta.total > 0 {
                            item(name: NSLocalizedString("TAG_COUNT"), value: "\(counts.tagMeta.total)")
                        }
                        if counts.media.total > 0 {
                            item(name: NSLocalizedString("MEDIA_COUNT"), value: "\(counts.media.total)")
                        }
                    }
                    item(name: NSLocalizedString("IS_UPDATABLE"), value: "\(index.isUpdatable ?? false)")
                    item(
                        name: NSLocalizedString("SIZE"),
                        value: dictionarySize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "..."
                    )
                }
                if dictionary.type == .term {
                    Section {
                        Picker(NSLocalizedString("LANGUAGE"), selection: $language) {
                            Text(NSLocalizedString("DICTIONARY_LANGUAGE_UNSPECIFIED"))
                                .tag(DictionarySettings.LookupLanguage?.none)
                            ForEach(DictionarySettings.LookupLanguage.allCases, id: \.self) { language in
                                Text(language.title)
                                    .tag(DictionarySettings.LookupLanguage?.some(language))
                            }
                        }
                        // the tag is written straight through to config.json; the lookup query keeps
                        // every enabled dictionary, so there is nothing to rebuild here
                        .onChange(of: language) { _, newValue in
                            DictionaryManager.shared.setDictionaryLanguage(
                                id: dictionary.info.id,
                                language: newValue
                            )
                            // the profile lists are saved titles, so a retag has to move it: out of
                            // the families it left and into the ones it joined
                            DictionaryProfileStore.shared.reconcile(
                                title: dictionary.info.index.title,
                                language: newValue
                            )
                        }
                    } footer: {
                        Text(NSLocalizedString("DICTIONARY_LANGUAGE_NOTE"))
                    }
                }
                Section {
                    Button(NSLocalizedString("REMOVE_DICTIONARY"), role: .destructive) {
                        DictionaryManager.shared.deleteDictionary(indexSet: dictionary.index, type: dictionary.type)
                        NotificationCenter.default.post(name: .dictionaryDictionariesChanged, object: nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle(dictionary.info.index.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton {
                        dismiss()
                    }
                }
            }
            .task(id: dictionary.info.path) {
                let path = dictionary.info.path
                dictionarySize = await Task.detached {
                    FileManager.default.folderSize(at: path)
                }.value
            }
        }
        .presentationDetents([.medium])
    }

    func item(name: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(name)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}

@available(iOS 18.0, *)
private struct DictionaryRecommendedListView: View {
    struct ExternalDictionary: Identifiable {
        var id: String { name }
        let name: String
        let description: String
        let indexUrl: String
        let homepageUrl: String
    }
    private let recommendedDictionaries: [(DictionaryType, [ExternalDictionary])] = [
        (.term, [
            .init(
                name: "JMdict",
                description: "A comprehensive Japanese–English dictionary maintained by the Electronic Dictionary Research and Development Group.",
                indexUrl: "https://github.com/yomidevs/jmdict-yomitan/releases/latest/download/JMdict_english_without_proper_names.json",
                homepageUrl: "https://github.com/yomidevs/jmdict-yomitan?tab=readme-ov-file#jmdict-for-yomitan"
            ),
            .init(
                name: "JMnedict",
                description: "A dictionary of Japanese proper names maintained by the Electronic Dictionary Research and Development Group.",
                indexUrl: "https://github.com/yomidevs/jmdict-yomitan/releases/latest/download/JMnedict.json",
                homepageUrl: "https://github.com/yomidevs/jmdict-yomitan?tab=readme-ov-file#jmnedict-for-yomitan"
            )
        ]),
        (.frequency, [
            .init(
                name: "Jiten",
                description: "A frequency dictionary based on the corpus from the media stats database at https://jiten.moe.",
                indexUrl: "https://api.jiten.moe/api/frequency-list/index",
                homepageUrl: "https://jiten.moe/other"
            )
        ]),
        (.pitch, [
            .init(
                name: "Wadoku Pitch Accent",
                description: "Pitch accent data from the Wadoku Japanese-German dictionary, converted for Yomitan. Free for private use.",
                indexUrl: "https://github.com/classicsc/wadoku-pitch-dictionary-for-yomitan/releases/latest/download/index.json",
                homepageUrl: "https://github.com/classicsc/wadoku-pitch-dictionary-for-yomitan"
            )
        ])
    ]

    @State private var dictionaryManager = DictionaryManager.shared
    @State private var safariUrl: URL?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let string = {
                        let note = NSLocalizedString("RECOMMENDED_DICTIONARIES_NOTE")
                        let learnMore = NSLocalizedString("LEARN_MORE")
                        var string = AttributedString(note + " " + learnMore)
                        if let range = string.range(of: learnMore) {
                            string[range].link = URL(string: "https://yomidevs.github.io/wiktionary-to-yomitan/download/")
                        }
                        return string
                    }()
                    Text(string)
                        .environment(
                            \.openURL,
                            OpenURLAction { url in
                                safariUrl = url
                                return .handled
                            }
                        )
                }
                ForEach(recommendedDictionaries, id: \.0) { type, dictionaries in
                    Section(type.sectionTitle) {
                        ForEach(dictionaries) { dictionary in
                            cell(for: dictionary, type: type)
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("RECOMMENDED_DICTIONARIES"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: .init(get: { safariUrl != nil }, set: { _ in })) {
                SafariView(url: $safariUrl)
            }
        }
        .presentationDetents([.medium])
    }

    func cell(for dictionary: ExternalDictionary, type: DictionaryType) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(dictionary.name)
                    .foregroundStyle(.primary)
                Text(dictionary.description)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                safariUrl = URL(string: dictionary.homepageUrl)
            } label: {
                Image(systemName: "safari")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.tint)

            let targetDictionaries = switch type {
                case .term: dictionaryManager.termDictionaries
                case .frequency: dictionaryManager.frequencyDictionaries
                case .pitch: dictionaryManager.pitchDictionaries
                case .kanji: dictionaryManager.kanjiDictionaries
            }
            let installed = targetDictionaries.contains(where: { $0.index.indexUrl == dictionary.indexUrl })
            GetButton {
                await dictionaryManager.downloadDictionary(indexUrl: dictionary.indexUrl, type: type)
            }
            .disabled(installed || dictionaryManager.isImporting || dictionaryManager.isUpdating)
        }
    }
}

private extension DictionaryType {
    var sectionTitle: String {
        switch self {
            case .term: NSLocalizedString("TERM_DICTIONARIES")
            case .frequency: NSLocalizedString("FREQUENCY_DICTIONARIES")
            case .pitch: NSLocalizedString("PITCH_DICTIONARIES")
            case .kanji: NSLocalizedString("KANJI_DICTIONARIES")
        }
    }
}

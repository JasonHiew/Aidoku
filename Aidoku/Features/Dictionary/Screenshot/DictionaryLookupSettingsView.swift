//
//  DictionaryLookupSettingsView.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 12/8/26.
//

import SwiftUI

/// The subset of the reader's dictionary settings that changes what a lookup returns, presented as a
/// sheet from the screenshot lookup screen's AA button.
///
/// It reuses the same keys and `SettingView` rows as `ReaderSettingsView` rather than keeping a
/// second copy of any setting, so a change made here is visible to the reader and the other way
/// around.
@available(iOS 18.0, *)
struct DictionaryLookupSettingsView: View {
    /// Called when the sheet goes away, so the host can re-run OCR if the lookup language or the
    /// active profile changed. The Done button calls it before dismissing; the host's presentation
    /// controller covers a swipe-down dismissal.
    var onClose: (() -> Void)?

    @StateObject private var dictionaryLookupEnabled = UserDefaultsBool(key: AppSettings.dictionary.enable.key)
    @State private var profileStore = DictionaryProfileStore.shared

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // profile ids are the values, so the settings-picker row cannot carry this
                    Picker(NSLocalizedString("PROFILE"), selection: Binding(
                        get: { profileStore.activeID },
                        set: { profileStore.setActive(id: $0) }
                    )) {
                        ForEach(profileStore.profiles) { profile in
                            Text(profile.name)
                                .tag(profile.id)
                        }
                    }
                    if dictionaryLookupEnabled.value {
                        NavigationLink {
                            DictionaryListView()
                        } label: {
                            Text(NSLocalizedString("DICTIONARIES"))
                        }
                    }
                    SettingView(setting: .init(
                        key: AppSettings.dictionary.enable.key,
                        title: NSLocalizedString("DICTIONARY_LOOKUP"),
                        value: .toggle(.init())
                    ))
                    SettingView(setting: .init(
                        key: AppSettings.dictionary.debugTrace.key,
                        title: NSLocalizedString("SHOW_LOOKUP_TRACE"),
                        value: .toggle(.init())
                    ))
                }
                if dictionaryLookupEnabled.value {
                    Section(NSLocalizedString("DICTIONARY_POPUP")) {
                        SettingView(setting: .init(
                            key: AppSettings.dictionary.displayMode.key,
                            title: NSLocalizedString("DISPLAY_MODE"),
                            value: .picker(.init(
                                values: DictionarySettings.DisplayMode.allCases.map(\.rawValue),
                                titles: DictionarySettings.DisplayMode.allCases.map(\.title)
                            ))
                        ))
                        SettingView(setting: .init(
                            key: AppSettings.dictionary.popupWidth.key,
                            title: NSLocalizedString("DICTIONARY_POPUP_WIDTH"),
                            requiresFalse: "\(AppSettings.dictionary.displayMode.key)"
                                + "==\(DictionarySettings.DisplayMode.fullWidth.rawValue)",
                            value: .stepper(.init(
                                minimumValue: 100,
                                maximumValue: 700,
                                stepValue: 10
                            ))
                        ))
                        SettingView(setting: .init(
                            key: AppSettings.dictionary.popupHeight.key,
                            title: NSLocalizedString("DICTIONARY_POPUP_HEIGHT"),
                            value: .stepper(.init(
                                minimumValue: 100,
                                maximumValue: 800,
                                stepValue: 10
                            ))
                        ))
                    }
                }
            }
            .navigationTitle(NSLocalizedString("DICTIONARY"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("DONE")) {
                        onClose?()
                        dismiss()
                    }
                }
            }
        }
    }
}

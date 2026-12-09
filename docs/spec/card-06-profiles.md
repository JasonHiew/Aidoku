# Card 06 — dictionary profiles

## Goal

A profile is a named set of dictionaries plus one lookup language. Switching profile changes both the
OCR language and which dictionaries can answer, so Japanese, Simplified Chinese and Traditional
Chinese each get their preferred set without editing per-dictionary tags first.

Today the only switch is `AppSettings.dictionary.lookupLanguage`, and `DictionaryManager
.termDictionaryTitles(for:)` then admits every dictionary whose tag shares that family. That is why an
installed CC-Canto or a traditional-only dictionary can answer a Simplified lookup.

## Model

New file `Aidoku/Core/Settings/Dictionary/DictionaryProfile.swift`.

```swift
struct DictionaryProfile: Identifiable, Equatable, Codable {
    var id: UUID
    var name: String
    var language: DictionarySettings.LookupLanguage
    var titles: [String]        // dictionary index titles, exactly as DictionaryInfo.index.title
}
```

`DictionarySettings.LookupLanguage` is a String-backed enum; add `Codable` to its conformance list so
the profile encodes by raw value.

`final class DictionaryProfileStore` in the same file:

- `static let shared`
- `private(set) var profiles: [DictionaryProfile]` — persisted as JSON in `UserDefaults` key
  `Dictionary.profiles`
- `var activeID: UUID` — persisted as the raw string in `Dictionary.activeProfile`
- `var active: DictionaryProfile?`
- `func profile(id: UUID) -> DictionaryProfile?`
- `func add(name: String, language: DictionarySettings.LookupLanguage) -> DictionaryProfile` — titles
  start as `DictionaryManager.shared.termDictionaryTitles(for: language)` so a new profile is usable
  immediately
- `func update(_ profile: DictionaryProfile)`
- `func delete(id: UUID)` — refuse to delete the last profile; if the active one goes, activate the
  first remaining one
- `func setActive(id: UUID)` — also writes `AppSettings.dictionary.lookupLanguage` to the profile's
  language, so the reader, the OCR language and the popup hand-off button all follow the profile
- `func reload()` — re-reads from `UserDefaults`

Seeding, when nothing is stored yet: three profiles named `Japanese`, `简体中文`, `繁體中文`, languages
`.japanese`, `.simplifiedChinese`, `.traditionalChinese`, titles from
`termDictionaryTitles(for:)`. Active profile is the one matching the current
`AppSettings.dictionary.lookupLanguage`, defaulting to the first.

## Lookup filtering

`LookupEngine.lookup` and `lookupCovering` take `titles: Set<String>? = nil`. `finish` filters results
so that a result counts when any of its glossaries' `dict_name` matches an allowed title (same key
normalisation the current family filter uses). When `titles` is nil the existing family filter runs
unchanged, so the reader keeps answering from every dictionary.

`ReaderDictionaryCoordinator.performLookup` gains `titles: Set<String>? = nil` and passes it through.

`ScreenshotLookupViewController`:

- `lookupProfile` is `DictionaryProfileStore.shared.active`, or nil when `languageOverride` is set (a
  shortcut's `lang=` still wins for that session)
- `lookupLanguage` becomes `languageOverride ?? lookupProfile?.language ?? AppSettings.dictionary
  .lookupLanguage.get()`
- the lookup passes `titles: lookupProfile?.titles` when there is no override
- the sheet's close handler must also re-run OCR when the active profile changed, not only when the
  language did: remember the active profile id when presenting, compare on close

## UI

### `DictionaryLookupSettingsView` (the AA sheet)

Replace the lookup-language picker with a profile picker: a `SettingView` is not suitable because the
values are profile ids, so use a plain `Picker` inside the section, bound to the store's active id,
with one row per profile title. Under it, a `NavigationLink` to `DictionaryListView`.

### `DictionaryListView`

New first section, `PROFILES`:

- one row per profile: name, with the language title as a secondary label, and a checkmark on the
  active one; tapping the row activates it
- swipe to delete (not the last profile)
- a `NavigationLink` on each row to `DictionaryProfileEditorView`
- toolbar `+` opens an alert with a name field and a language picker, then creates the profile and
  opens its editor

### New `Aidoku/Features/Settings/Dictionaries/DictionaryProfileEditorView.swift`

`Form` with:

- name `TextField`
- language `Picker` over `LookupLanguage.allCases`
- a section listing every installed term dictionary with a toggle per row, bound to `titles`; the
  list is all dictionaries, not just the profile's family, with the family ones first
- a "Set as active" toggle row, or rely on the list, but the editor must show whether this profile is
  active
- changing the language does not silently rewrite `titles`; it only changes the tag, and a footer
  explains that
- changes save to the store on every edit (no explicit save button)

## Strings

Add to `Aidoku/App/Resources/Localization/en.lproj/Localizable.strings` only:

```
"PROFILES" = "Profiles";
"PROFILE" = "Profile";
"PROFILE_NAME" = "Name";
"PROFILE_LANGUAGE" = "Language";
"PROFILE_DICTIONARIES" = "Dictionaries";
"PROFILE_FOOTER" = "Only the dictionaries switched on here answer lookups made with this profile.";
"ADD_PROFILE" = "Add Profile";
"DELETE_PROFILE" = "Delete Profile";
"NO_PROFILE_DICTIONARIES" = "No dictionaries selected";
```

## Constraints

- No git commands of any kind. The orchestrator commits.
- No new dependencies.
- Reader behaviour: `performLookup` called from the reader passes no titles and must behave exactly as
  before.
- Swift 5 language mode, 4-space indent, 120 columns, licence headers on new files.
- Deployment target stays iOS 15.0; dictionary code stays `@available(iOS 18.0, *)`.
- Do not machine-translate into other locales.

## Done when

- `xcodebuild -project Aidoku.xcodeproj -scheme Aidoku -destination 'generic/platform=iOS Simulator'
  -skipPackagePluginValidation build` succeeds with zero errors.
- A profile restricts lookups to its titles: with a profile whose titles are `["CC-CEDICT"]`, a
  Simplified lookup returns only CC-CEDICT glossaries.
- Switching profile changes the popup hand-off button (Pleco for Chinese, Shirabe Jisho for Japanese).
- Existing behaviour with no profiles stored is unchanged after seeding.

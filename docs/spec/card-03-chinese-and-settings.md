# Card 03 — dictionary settings on the lookup screen, and Chinese

Three asks from him: an AA-style button on the lookup screen that opens only the dictionary
settings, Chinese support for the same screen, and downloadable Chinese dictionaries offered by
default.

Read `Aidoku/Features/Dictionary/Screenshot/ScreenshotLookupViewController.swift` first; it is the
host all three changes attach to.

## 1. A lookup language

He cannot use the screen for Chinese today: OCR auto-detects and the Japanese dictionary answers for
Chinese text, which is what his screenshot shows (国 looked up in JMdict).

- New file `Aidoku/Core/Settings/Dictionary/LookupLanguage.swift`, following `LookupGesture`:

```swift
enum LookupLanguage: String, SettingsValue, CaseIterable {
    case japanese = "ja"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
}
```

Give it `title` (localised), `ocrLanguage` (`"ja-JP"`, `"zh-Hans"`, `"zh-Hant"`) and
`isJapanese`.
- `DictionarySettings`: add `lookupLanguage = SettingsKey<LookupLanguage>("Dictionary.lookupLanguage",
  default: .japanese)` and put it in `keys`.
- `TextRecognizer+Analysis.analyze(_:language:)` currently only applies `language` when
  `AppSettings.dictionary.restrictOCRLanguages` is on. Add a `forceLanguage: Bool = false` parameter
  so the screenshot host can pin the language; leave every existing call site behaving exactly as
  now.
- The screenshot screen analyses with `AppSettings.dictionary.lookupLanguage.get().ocrLanguage` and
  `forceLanguage: true`. Re-run the analysis when the language changes while the screen is up.
- The Shirabe button is Japanese only: when the lookup language is not Japanese, pass
  `shirabeLookupTerm: nil` so the popup hides it. Today `PopupView` always passes `onShirabe`; make it
  pass nil when the term is nil, so the book button disappears.
- The reader must not change: it keeps its own language and its own gate.

## 2. The AA button, dictionary settings only

- In the lookup screen chrome, add a second circular button on the right, same 44 pt style as the
  close button, SF Symbol `textformat.size`, accessibility label "Dictionary settings".
- It presents `DictionaryLookupSettingsView` as a sheet (`.pageSheet`, grabber on).
- New file `Aidoku/Features/Dictionary/Screenshot/DictionaryLookupSettingsView.swift`, a SwiftUI
  `NavigationStack` + `Form`, title "Dictionary", containing only:
  - Lookup Language picker (the enum above)
  - Dictionary Lookup toggle (`AppSettings.dictionary.enable.key`)
  - Dictionaries → NavigationLink to the existing `DictionaryListView`
  - Display Mode picker and Popup Width / Popup Height steppers, bound to the existing keys
  - Done button that dismisses
- Reuse the existing keys and `UserDefaultsBool`/`SettingsKey` patterns. Do not build a second copy of
  any setting.
- Check that `DictionaryListView` can be pushed inside your own `NavigationStack` without missing
  environment objects; if it needs something, supply it rather than editing it.
- If the language changed when the sheet closes, re-run OCR on the current image.

## 3. Chinese dictionaries offered by default

Add a small built-in catalogue with three entries, all Yomitan-format zips that the existing
`hoshidicts` importer already reads (verified: CC-CEDICT is Yomitan format 3 with term banks,
structured-content glossaries, `isUpdatable`, `indexUrl`, `downloadUrl`).

| Name | URL | Size | What it is |
|---|---|---|---|
| CC-CEDICT | `https://github.com/MarvNC/cc-cedict-yomitan/releases/latest/download/CC-CEDICT.zip` | 7.7 MB | Chinese to English, pinyin |
| 萌典 國語辭典 | `https://github.com/Fighter1/moe-dict-yomitan/releases/latest/download/moe-revised-pinyin.zip` | 27 MB | Chinese to Chinese, Taiwan, pinyin |
| 漢語大詞典 (light) | `https://github.com/caocaochan/hydcd-yomitan/releases/latest/download/hydcd-qiding-yomitan-light.zip` | 51 MB | Chinese to Chinese, full |

- New file `Aidoku/Core/Dictionary/DictionaryCatalog.swift` with a `struct DictionaryCatalogEntry`
  (title, subtitle, url, approximate size, licence note) and the list above.
- In `DictionaryListView`, add a section above the installed ones, titled "Chinese dictionaries",
  listing entries that are not installed yet, each with a Download button.
- Download with `URLSession` to `FileManager.default.temporaryDirectory`, then hand the file url to the
  existing `dictionaryManager.importDictionary(from:)`. Show a per-row progress state, a failure
  message, and refresh the list when the import finishes. Delete the temp file afterwards.
- Match what `DictionaryListView` already does for import because it is the same importer.
- Do not auto-download anything; the buttons are the default offer.

## Non-goals

No OCR engine change, no Core ML, no new dependency, no change to the reader's settings sheet, no
change to how Japanese dictionaries import or update.

## Verify what you can

No Swift toolchain here, so nothing compiles on this machine. Read every edited file end to end,
confirm each symbol exists in this tree, keep the diff tight, and do not touch the pbxproj (the app
target is a file-system synchronized group, so new files under `Aidoku/` are picked up).

## Report

Files created and edited, the exact OCR call for each language, where the catalogue is rendered, how
a download becomes an installed dictionary, and anything you could not confirm.

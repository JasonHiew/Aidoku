# Card 04 — dictionary profiles by language, and one more ZH-EN dictionary

He wants what Yomitan calls profiles: a Japanese set and a Chinese set, each reachable from its own
shortcut, and Chinese lookups that answer from Chinese dictionaries instead of JMdict. He has already
installed and confirmed that the Chinese dictionaries work, so this card is about separation, not
about OCR or import.

Read `Aidoku/Core/Dictionary/HoshiReader/LookupEngine.swift`,
`Aidoku/Core/Dictionary/DictionaryManager.swift`, `Aidoku/Core/Dictionary/HoshiReader/DictionaryModels.swift`
and `Aidoku/Features/Settings/Dictionaries/DictionaryListView.swift` before editing.

## 1. Tag every dictionary with a language

- `DictionaryModels.DictionaryConfig.DictionaryEntry` already persists `category` per dictionary;
  add `var language: String?` beside it, so nothing else about config.json changes and old files still
  decode (the field is optional).
- `DictionaryInfo` gains `var language: LookupLanguage?`, filled from that entry in
  `collectDictionaries`.
- `DictionarySettings.LookupLanguage` (already in the tree) is the shared type: japanese,
  simplifiedChinese, traditionalChinese. Do not define a second enum.
- Inference on import, in `DictionaryCatalog`-driven imports and in `importDictionary`:
  - catalogue entries carry their language;
  - anything else defaults to nil, which means Japanese, so existing behaviour is unchanged.
- `DictionaryInfoView` (in `DictionaryListView.swift`) gets a "Language" picker over the three cases
  plus an empty "Unspecified" option, writing through to the config and reloading. The dictionary row
  shows the tag in its secondary text.

## 2. Filter results, do not rebuild the query

Rebuilding the hoshidicts query per lookup is too slow (it re-reads every term bank) and would break
the reader. Keep one query with every enabled dictionary and filter the results instead:

- `LookupEngine.lookup(_ str:, maxResults:, scanLength:, language: LookupLanguage? = nil)`:
  when `language` is non-nil, ask `DictionaryManager` for the titles tagged with that language and
  drop every result whose `term.glossaries` has no glossary from one of those titles. A result that
  has no glossaries at all is dropped too. Nil keeps today's behaviour exactly.
- Keep the surviving order the engine returned, so dictionary priority still decides rank.
- `ReaderDictionaryCoordinator.performLookup` gains `language: LookupLanguage? = nil` and passes it
  through. Reader call sites stay unchanged (nil), the screenshot host passes its language.

## 3. A shortcut per profile

- `ScreenshotLookupIntent` gains an optional `@Parameter(title: "Language") var language: LookupLanguage?`.
  Make `LookupLanguage` usable as an intent parameter by extending it with `AppEnum` in the intent
  file (type display name plus a display representation per case); keep the `SettingsValue`
  conformance where it is.
- The action sheet screen takes an override: `ScreenshotLookupViewController(language:)` that, when
  set, is used for OCR and for result filtering for that session and does not write the global
  setting. `aidoku://lookup?lang=zh-Hans` does the same for the URL route.
- With no override, the screen uses `AppSettings.dictionary.lookupLanguage` as it does now.
- Two shortcuts therefore behave like two profiles: Take Screenshot → Look Up Screenshot (Japanese)
  and Take Screenshot → Look Up Screenshot (Chinese, Simplified).

## 4. One more ZH-EN dictionary in the catalogue

Add `CC-Canto` (Cantonese to English, same release repo as CC-CEDICT, verified reachable):

`https://github.com/MarvNC/cc-cedict-yomitan/releases/latest/download/CC-Canto.zip`

Title it "CC-Canto", subtitle "Cantonese to English, Jyutping", tag it traditional Chinese. Leave the
existing three entries alone, but tag them: CC-CEDICT simplified Chinese, 萌典 and 漢語大詞典
traditional Chinese.

The better Mandarin to English dictionaries (Oxford 牛津英汉汉英, DrEye 譯典通, Wenlin ABC, Tuttle)
only exist in a Google Drive collection, so they are not catalogue material; do not add Drive links.

## Non-goals

No per-lookup query rebuild, no second LookupEngine instance, no change to the reader's own
gestures or its popup, no OCR change, no new dependency.

## Verify what you can

No Swift toolchain on this machine. Read every edited file end to end, confirm each symbol exists in
the tree, keep the diff tight, and do not touch the pbxproj.

## Report

Files created and edited, how a dictionary gets its language, where filtering happens, how the
intent parameter reaches the screen, and anything you could not confirm.

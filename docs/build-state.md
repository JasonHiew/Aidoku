# Build state — Aidoku screenshot lookup

Updated 2026-12-07 08:16 MYT. This file is read by the status ping; keep it true.

## Install this (v6)

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-425b5f4.ipa`

14.95 MB, sha256 `90fe4ba87a5e74ec804c1748edaedf6d195e0b8389f3a1df0b21428b56f6db0e`, built from
commit `425b5f4` by CI run 48031660117 (10m2s, success).

### v6 — Chinese, and dictionary settings on the lookup screen

- **AA button** in the lookup screen chrome (right side, `textformat.size`) opens a sheet with only
  the dictionary settings: Lookup Language, Dictionary Lookup toggle, Dictionaries, Display Mode,
  Popup Width and Height. Closing it re-runs OCR when the language changed.
- **Lookup Language** (`Dictionary.lookupLanguage`, default Japanese): Japanese, Simplified Chinese,
  Traditional Chinese. The screenshot screen pins Vision to `ja-JP` / `zh-Hans` / `zh-Hant` instead of
  auto-detecting, which is what made Chinese text answer from JMdict. The Shirabe book button hides
  when the language is not Japanese.
- **Chinese dictionary catalogue** in Settings → Dictionaries → "Chinese Dictionaries", three
  Yomitan-format releases downloaded and imported on tap:
  CC-CEDICT (7.7 MB, Chinese to English, pinyin),
  萌典 國語辭典 (27 MB, Chinese to Chinese, Taiwan),
  漢語大詞典 light (51 MB, Chinese to Chinese; the project labels its data private research use only).
- Verified in the artifact: catalogue URLs are in the binary, the new string keys are in the bundle,
  the App Shortcut metadata is unchanged. Not verified on device: the three imports, and Chinese OCR
  accuracy.

### v5

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-b28191f.ipa`

14.9 MB, sha256 `777624d26b2ec56417f4d5f5a34b8eb00d80819b369abb0075847a778fc400ef`, built from
commit `b28191f` by CI run 47724471155 (7m32s, success).

### v5

Bug in shared OCR code, not in the card: Vision's bounding boxes are normalized with **y up**
(`normalizedImagePoint` does `1 - y`), so `orderVertical` and `orderHorizontal` were sorting every
multi-observation cluster **bottom to top**. A `こんにちは` that Vision split in two was ordered
`にちは, こん`, so tapping こ returned a one-observation slice: `こん`. Both sorts now go top to bottom.
The reader gets the same fix, since it is the same function.

### v4

- The lookup screen is now full screen and pinch-zoomable (up to 6x), black background, a floating
  circular close button and the title over the page, the way the reader presents a page. At zoom 1
  the image view is exactly the scroll view's size, so the tap-to-word maths is unchanged, and the
  popup is anchored through the zoom transform.
- v3's IPA stays at `aidoku-ocr-e715985.ipa` as the fallback. v1 and v2 were deleted.

### v3

- Each entry header's book button now sends **that entry's** headword. Tapping the book on the 浦部
  header opens `shirabelookup://search?w=浦部`; the 浦 header sends 浦. Before, every book button sent
  the first entry.

### What v2 changes

- **Aidoku now appears in Shortcuts.** It ships an App Intent `ScreenshotLookupIntent` and an
  `AppShortcutsProvider`, so the action is listed under Aidoku and can be bound straight to the
  Action Button. `Metadata.appintents` in the built app carries it.
- **The screen pastes by itself.** Opening it reads the clipboard on appearance when the caller
  allows it, so the Action Button flow needs no second tap.
- **A new request replaces the old one.** Running the shortcut again while the screen is open swaps
  the image, dismisses the open popup and re-runs OCR instead of stacking a second screen.
- **Shirabe gets the headword.** The button now sends the first dictionary entry's expression, not
  the OCR slice from the tapped character to the end of the block.
- **The screen looks like the app.** Page sheet with a navigation bar titled "Look Up" and a Done
  button, `UnavailableView` empty and no-text states, tinted buttons.

## Shortcut to create

Either of these works; the first is the one to use because it passes the image directly and never
touches the clipboard.

1. Shortcuts → new shortcut → **Take Screenshot** → **Look Up Screenshot** (under Aidoku) →
   Settings → Action Button → Shortcut → that shortcut.
2. Fallback: **Take Screenshot** → **Copy to Clipboard** → **Open URLs** → `aidoku://lookup`.

For the clipboard fallback, allow pasting once: Settings → Apps → Aidoku → Paste from Other Apps →
Allow.

## Where the work is

- Fork: `JasonHiew/Aidoku` (private fork of `Aidoku/Aidoku`, GPL-3.0), branch `feature/screenshot-lookup`
- `main` still tracks upstream at `40e3311`, so upstream changes can be pulled as usual
- Made private on 2026-12-07 at his request. Workflows stayed active, but private-repo macOS runners
  are billed at $0.062/min against the plan's included compute, so an 8-minute archive costs about
  $0.50 and roughly 20 to 25 builds fit in the Free plan's monthly allowance. Batch changes before
  pushing rather than building per commit.
- Local tree: `~/workspace/aidoku-ocr`
- Card handed to pi: `docs/spec/card-01-screenshot-lookup.md`
- Rules pi must follow in this fork: `AGENTS.md`
- pi run metrics and CI numbers: `docs/experiment/metrics.md`

## What the build does

`aidoku://lookup` opens a screenshot lookup screen: it reads the clipboard image (or a photo from the
library), runs Aidoku's existing on-device Vision OCR over it, and a tap on a recognized line opens
the existing dictionary popup. The popup gains one action, a book icon, that opens the looked-up
headword in Shirabe Jisho (`shirabelookup://search?w=…`). The reader is unchanged apart from that one
extra popup button.

## Status

- [x] Feasibility research (`~/workspace/research/ocr-dictionary-app-feasibility.md`)
- [x] pi implementation, card `docs/spec/card-01-screenshot-lookup.md`
- [x] Hermes review of the diff, plus the artifact check
- [x] CI archive on `xcode-27`, run 47714579460, 8m31s, success
- [x] IPA verified to carry the change and served
- [ ] On-device test: install, run the shortcut, tap a line, check the popup and the Shirabe button

## Verified in the artifact (not in the log)

- `Info.plist` carries `LSApplicationQueriesSchemes = ['shirabelookup']` and scheme `aidoku`
- Mach-O carries `shirabelookup://search?w=`, `ScreenshotLookupViewController`,
  `Dictionary.lookupFromImage`
- base English strings table carries the three new UI keys

## Not verified yet

- The flow itself, which needs the phone: paste permission, OCR accuracy on his pages, popup
  placement over the screenshot, and whether a cold launch from the Action Button lands on the lookup
  screen.
- Mining from a screenshot writes an Anki card whose source/manga/chapter keys are empty strings. If
  that shows up as a junk deck entry, card 02 is to give a screenshot a synthetic `Screenshot <date>`
  identity.
- Vision stays the OCR engine. A Core ML manga-OCR pack (CER 1.1% vs 18.7% measured on manga pages)
  is the next quality step, deliberately out of this card.

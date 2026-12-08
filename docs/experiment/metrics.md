# Metrics — card 01, screenshot lookup (2026-12-07 MYT)

Same shape as the broken-telephone build logs: what the coder cost, how much code came out, how
long the build took. Numbers are from the pi event log (`docs/experiment/pi-runs/card-01.jsonl.gz`)
and `git diff --numstat`, not from estimates.

## pi run, card 01

- wall clock: 9 min 30 s (06:58:55 → 07:08:25)
- turns: 91, messages: 209
- tool calls: 116 total — bash 90, edit 15, read 10, write 1
- tokens: 131,516 input, 59,600 output, 6,766,336 cache read, 6,957,452 total
- cost: $0.13 (opencode-go, deepseek-v4.1-flash)
- transcript: `docs/experiment/pi-runs/card-01.jsonl.gz` (524 KB compressed, 7.3 MB raw)

## Code size

10 files changed in `Aidoku/`, +419 / -6:

- `Aidoku/Features/Dictionary/Screenshot/ScreenshotLookupViewController.swift` +313 (new)
- `ReaderDictionaryCoordinator.swift` +23 / -3 (host protocol)
- `Settings.swift` +18 / -1, `SettingsView.swift` +7 (settings row)
- `PopupView.swift` +21, `PopupWebView.swift` +9 / -1, `popup.js` +4 (Shirabe button)
- `AppDelegate.swift` +11 / -1 (`aidoku://lookup`)
- `Info.plist` +4 (`LSApplicationQueriesSchemes`), `Localizable.strings` +9

## Review cost (Hermes side)

Not measured in tokens here: this session's own usage is billed to the same key but the runtime does
not expose a per-turn counter. The review was a manual read of the whole diff plus six symbol checks
(`path.present`, `Setting.init(requires:value:)` in AidokuRunner, `barsHidden`, `dismissAllPopups`,
`observations`, `findText`'s aspect-fit maths).

## pi run, card 02 (the three defects he reported)

- wall clock: 8 min 39 s, 65 turns, 77 tool calls — bash 56, read 10, edit 9, write 2
- tokens: 102,484 input, 60,814 output, 3,855,872 cache read, 4,019,170 total
- cost: $0.085
- code: 7 files in `Aidoku/`, +375 / -93 (the screen rewrite is the bulk)
- one fix was mine, not pi's: `static var title` had to be typed `LocalizedStringResource`, or
  `ScreenshotLookupIntent` would not conform to `AppIntent`

## pi run, card 03 (Chinese, AA sheet, catalogue)

- wall clock: 24 min 55 s, 95 turns, 123 tool calls — bash 76, read 22, edit 21, write 4
- tokens: 1,013,195 input, 59,462 output, 6,139,520 cache read, 7,212,177 total
- cost: $0.24 (the input bill jumped because it read the whole dictionary and popup tree)
- code: 7 files changed, +234 / -9, plus 3 new files (catalogue, lookup language, settings sheet)

## pi runs, cards 04 and 05

- card 04 (profiles, language tags, CC-Canto): 12 min 4 s, 73 turns, 99 tool calls, 5.7M tokens, $0.11
- card 05 (order regroup, Edit button, Pleco): 5 min 8 s, 40 turns, 51 tool calls, 1.8M tokens, $0.04
- together: 14 files changed, +448 / −70

## CI v9

- run 48071185700, commit `5cc8dd3`, 17 min 41 s (slow runner), success
- artifact 14,974,391 bytes, sha256 `f2529d11b950668d12cb604967c909ded36efa2591bae6674cac0fc5e9cbf6f2`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-5cc8dd3.ipa` (200)

## CI v8

- run 48039558630, commit `1592547`, 12 min 59 s, success
- artifact 14,976,471 bytes, sha256 `f44ddc1a90ecfa3488824d4eda92a5f99d9c24f5ab44ad2974adf48471648fe9`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-1592547.ipa` (200)
- in the bundle: `shirabelookup` and `plecoapi` in `LSApplicationQueriesSchemes`, both URL builders,
  the CC-Canto catalogue URL, the App Shortcut metadata

## CI v7

- run 48034581379, commit `e6fab4b`, 10 min 57 s, success — the Liquid Glass chrome
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-e6fab4b.ipa` (kept as rollback)

## CI v6

- run 48031660117, commit `425b5f4`, 10 min 2 s, success
- artifact 14,951,112 bytes, sha256 `90fe4ba87a5e74ec804c1748edaedf6d195e0b8389f3a1df0b21428b56f6db0e`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-425b5f4.ipa` (200)
- in the bundle: the three catalogue asset names, the new string keys, the App Shortcut metadata

## CI v5

- run 47724471155, commit `b28191f`, 7 min 32 s, success
- artifact 14,922,599 bytes, sha256 `777624d26b2ec56417f4d5f5a34b8eb00d80819b369abb0075847a778fc400ef`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-b28191f.ipa` (200)

## Housekeeping

- v1, v2 and v3 IPAs deleted as superseded; v4 kept as the rollback beside v5

## CI v4

- run 47723050307, commit `4c6a14a`, 7 min 39 s, success
- artifact 14,920,954 bytes, sha256 `776baa670c71637e7f6195779717c8d287fdfdd51bedcd34bca04e18250bf103`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-4c6a14a.ipa` (200)
- bundle check again: `app.aidoku.Aidoku` 0.9.1 (2), `['shirabelookup']`, App Shortcut present

## Housekeeping

- v1 (`aidoku-ocr-4419b84.ipa`) and v2 (`aidoku-ocr-491e48f.ipa`) deleted from
  `~/hermes-webui/static` on request, 29.7 MB freed
- v3 (`aidoku-ocr-e715985.ipa`) kept as the rollback

## CI v3

- run 47721000480, commit `e715985`, 12 min 16 s, success (slower runner than v2)
- artifact 14,922,443 bytes, sha256 `ea0b4416023bd0b41cc700a8c554361f8a96356ae909ac418f497f0dd2a3bb00`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-e715985.ipa` (200)
- `Metadata.appintents/extract.actionsdata` still carries `Look Up Screenshot` and `text.viewfinder`

## CI v2

- run 47719783985, commit `491e48f`, 5 min 54 s, success
- artifact 14,921,803 bytes, sha256 `5066c21620bf31da299142b6bc22dfe6cf983112a95948d2db41da239d7bdb4d`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-491e48f.ipa` (200,
  `application/octet-stream`)
- `Metadata.appintents` in the bundle carries `Look Up Screenshot` and `text.viewfinder`, so Shortcuts
  has something to list; `en.lproj/Localizable.strings` carries `LOOK_UP` and
  `SCREENSHOT_LOOKUP_EMPTY_TEXT`

## CI v1

- run 47714579460 (`Build and upload nightly ipa`, hosted `xcode-27`), commit `4419b84`
- wall clock 8 min 31 s, ended 07:19 MYT, conclusion success
- artifact `Aidoku-iOS_nightly-4419b84.ipa`, 14,835,532 bytes
- sha256 `4dc3de2ce75bcbf5d81b5953470cb0324bdd7088306ad8c1cad9610a28c83d7a`
- served at `https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-4419b84.ipa` (verified 200,
  `application/octet-stream`)

### What the artifact proves

Read out of the built bundle, not out of the log:

- `Info.plist`: `LSApplicationQueriesSchemes = ['shirabelookup']`, URL schemes `['aidoku']`,
  `CFBundleIdentifier app.aidoku.Aidoku` 0.9.1 (2), so it installs over his current Aidoku as an
  upgrade
- `Aidoku` Mach-O: `shirabelookup://search?w=` ×1, `ScreenshotLookupViewController` ×3,
  `SCREENSHOT_LOOKUP_DISABLED_TEXT` ×1, `Dictionary.lookupFromImage` ×1
- `en.lproj/Localizable.strings`: `LOOK_UP_FROM_IMAGE`, `NO_TEXT_FOUND`, `PASTE_FROM_CLIPBOARD` all
  present

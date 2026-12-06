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

## CI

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

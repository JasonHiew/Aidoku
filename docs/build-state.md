# Build state — Aidoku screenshot lookup

Updated 2026-12-07 07:22 MYT. This file is read by the 08:30 status ping; keep it true.

## Install this

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-4419b84.ipa`

14.8 MB, sha256 `4dc3de2ce75bcbf5d81b5953470cb0324bdd7088306ad8c1cad9610a28c83d7a`, built from
commit `4419b84` of `JasonHiew/Aidoku` branch `feature/screenshot-lookup` by CI run 47714579460.

It keeps bundle id `app.aidoku.Aidoku` and version 0.9.1 (2), so installing it over the current
Aidoku is an upgrade: library, sources, dictionary files and Anki settings stay. Export an Aidoku
backup first (Settings → Backup) as insurance. Install it the same way the current build was
installed.

## Then make it reachable from the Action Button

1. Shortcuts → new shortcut "Lookup screenshot"
2. Actions in order: **Take Screenshot** → **Copy to Clipboard** → **Open URLs** → `aidoku://lookup`
3. Settings → Action Button → Shortcut → "Lookup screenshot"
4. First run asks to allow pasting from another app. Settings → Apps → Aidoku → Paste from Other Apps
   → Allow removes that prompt for good.

Without a shortcut the same screen is reachable from Settings → Dictionary → "Look up from image",
which opens with Paste and Choose photo buttons.

## Where the work is

- Fork: `JasonHiew/Aidoku` (public fork of `Aidoku/Aidoku`, GPL-3.0), branch `feature/screenshot-lookup`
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

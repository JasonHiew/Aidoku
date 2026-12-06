# Build state — Aidoku screenshot lookup

Updated 2026-12-07 07:05 MYT. This file is read by the 08:30 status ping; keep it true.

## Where the work is

- Fork: `JasonHiew/Aidoku` (public fork of `Aidoku/Aidoku`, GPL-3.0), branch `feature/screenshot-lookup`
- Local tree: `~/workspace/aidoku-ocr`
- Card handed to pi: `docs/spec/card-01-screenshot-lookup.md`
- Rules pi must follow in this fork: `AGENTS.md`

## What the change does

`aidoku://lookup` opens a screenshot lookup screen: it reads the clipboard image (or a photo picked
from the library), runs the app's existing on-device Vision OCR, and a tap on a recognized line opens
the existing dictionary popup. The popup gains one action that opens the headword in Shirabe Jisho
(`shirabelookup://search?w=…`). A Settings row "Look up from image" opens the same screen without a
shortcut.

## Status

- [x] Feasibility research (`~/workspace/research/ocr-dictionary-app-feasibility.md`)
- [ ] pi implementation — running
- [ ] Code review of pi's diff by Hermes
- [ ] Commit + push, CI archive on `xcode-27`
- [ ] IPA verified to carry the change, served for install

## Install (once the IPA exists)

The fork keeps bundle id `app.aidoku.Aidoku`, so installing over the current Aidoku is an upgrade and
keeps the library, sources and dictionaries. Export an Aidoku backup first (Settings → Backup) as
insurance, then install the IPA the same way the current build was installed.

## Shortcut to create after install

1. Shortcuts → new shortcut "Lookup screenshot"
2. Actions, in order: **Take Screenshot** → **Copy to Clipboard** → **Open URLs** → `aidoku://lookup`
3. Settings → Action Button → Shortcut → "Lookup screenshot"
4. First run asks to allow pasting from another app; Settings → Apps → Aidoku → Paste from Other Apps
   → Allow removes that prompt for good.

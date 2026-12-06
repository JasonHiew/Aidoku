# Card 01 — screenshot lookup

## Goal

Press the iPhone Action Button; the shortcut takes a screenshot, copies it and opens
`aidoku://lookup`. The app shows that image, runs the existing on-device OCR, and a tap on a line
opens the existing dictionary popup. The popup gains one button that opens the same headword in
Shirabe Jisho.

## Read these first (they are the code you extend)

- `Aidoku/Core/Dictionary/TextRecognizer/TextRecognizer.swift` and `TextRecognizer+Analysis.swift`:
  `TextRecognizer()`, `analyze(_ image: UIImage, language: String?) async`, fills `observations`.
  iOS 18+ only, Apple Vision, already local.
- `TextRecognizer+Lookup.swift`: `findText(at:in:imageSize:) -> Result?` maps a point inside a
  `UIImageView` to a `Result` (text, `charRect`, `charRects`). That is exactly what a tap needs.
- `Aidoku/Features/Dictionary/ReaderDictionaryCoordinator.swift`: `performLookup(text:contextText:
  anchorRect:charRects:appendPopup:page:)` and `init(owner: ReaderViewController)`. It builds and
  positions the popup, draws the highlight and hosts `PopupView`.
- `Aidoku/Features/Dictionary/Popup/PopupView.swift` and `PopupWebView.swift`, plus
  `Popup/popup.js` / `popup.css` for the content.
- `Aidoku/Features/Reader/Readers/Paged/ReaderPagedViewController.swift:1191 recognizedText(at:)`
  — the existing point-to-text mapping, including the coordinate conversion into the host view.
- `Aidoku/App/AppDelegate.swift:494 handleUrl(url:)` already routes `aidoku://…`.
- `Aidoku/Features/Settings/Settings.swift`, dictionary section around lines 700-830.
- `Aidoku/Core/Dictionary/HoshiReader/AnkiManager.swift` for how the popup already triggers actions.

Verified: the app target uses a **file-system synchronized group** (`path = Aidoku` in
`Aidoku.xcodeproj/project.pbxproj`), so a new `.swift` file under `Aidoku/` compiles with no project
edit. Do not touch `Aidoku.xcodeproj`.

## Task 1 — give the popup a host protocol

The coordinator is typed to `ReaderViewController` and only uses `owner.view.barsHidden`,
`owner.manga.sourceKey`, `owner.manga.key` and `owner.chapter.key`. Introduce a small protocol (for
example `DictionaryPopupHost`) that supplies exactly those, make `ReaderViewController` conform using
its existing values, and retype the coordinator's `owner` to it. Reader behaviour must stay identical.

Acceptance: outside the conformance and the `owner` type, no functional edit to the reader or the
coordinator.

## Task 2 — the screen

New file `Aidoku/Features/Dictionary/Screenshot/ScreenshotLookupViewController.swift`,
`@available(iOS 18.0, *)`, a `UIViewController`:

- `UIImageView`, `.scaleAspectFit`, filling the view; a plain background.
- Tap handling: convert the tap into image-view coordinates, call
  `recognizer.findText(at:in:imageSize:)`; on a hit convert `charRect`/`charRects` into the host
  view's coordinates the way `ReaderPagedViewController.recognizedText(at:)` does, then call
  `coordinator.performLookup(...)` with `contextText` set to the recognised text of the containing
  cluster when available (otherwise the line text) and `page = 0`.
- A close button; `isModalInPresentation = false`.
- The image view carries an accessibility label naming how many lines were recognised.

## Task 3 — run the OCR

On `viewDidLoad`, when an image is present: show a spinner, run
`let recognizer = TextRecognizer(); await recognizer.analyze(image, language: nil)`, hide the
spinner. Empty `observations` shows "No text found" with Retry. Do not call
`AppSettings.dictionary.isOCREnabled(language:)` here, that is the reader's gate. If
`AppSettings.dictionary.enable.get()` is false, show one line telling the user to enable Dictionary
in Settings.

## Task 4 — intake

- Opened from `aidoku://lookup`: use `UIPasteboard.general.image` when it exists.
- Otherwise an empty state with two buttons, "Paste from clipboard" and "Choose photo". The second
  presents `PHPickerViewController` (import PhotosUI) for a single image loaded through
  `loadObject(ofClass: UIImage.self)`. PHPicker needs no photo permission, so request none.

## Task 5 — the URL entry

In `handleUrl(url:)` add a branch for `url.host == "lookup"` that presents the screen
`.overFullScreen` from `topViewController`, with the clipboard image when present. Leave
`addSourceList`, the source/manga deep links and the OAuth callbacks exactly as they are. Honour
`aidoku://lookup?paste=0` by opening without reading the clipboard, for testing.

## Task 6 — a way in without the shortcut

In the dictionary settings section add a row "Look up from image" that presents the same screen with
the empty state, following the existing row helpers and their `requires:` gating.

## Task 7 — Shirabe hand-off

- In the popup's action area add one button that opens
  `shirabelookup://search?w=<percent-encoded headword>`, where the headword is the string passed to
  `performLookup`, never the surrounding sentence. Use `UIApplication.shared.open`; when
  `canOpenURL` is false do nothing visible.
- `Aidoku/Info.plist`: add `LSApplicationQueriesSchemes` containing `shirabelookup`.
- Follow how the popup already wires its Anki buttons; do not restructure `popup.js` beyond one
  added action.

## Non-goals

No Core ML or manga-OCR model, Vision only. No share extension, no App Intent, no new URL scheme. No
change to reader gestures, popup layout or existing settings defaults. No new dependency.

## How to verify without a compiler

There is no Swift toolchain on this machine and no build is possible here, so:

- Re-read every edited file end to end for type errors, missing imports, `@available` annotations and
  actor isolation.
- For every symbol you call that you did not define, `grep` it in this tree and confirm the exact
  signature.
- Keep the diff small. A large unverifiable diff is a defect of this card, not thoroughness.

## Report

List files created and edited, the exact `performLookup` call you wired, how the Shirabe term is
derived, what you could not confirm, and the single riskiest line of the change.

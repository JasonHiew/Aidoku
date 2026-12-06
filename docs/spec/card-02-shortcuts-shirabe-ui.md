# Card 02 — Shortcuts presence, Shirabe term, and the screen's look

Three defects from the first on-device test. Card 01's work is on the branch already; you are
extending it, not starting over.

## 1. Aidoku has nothing in the Shortcuts app

Card 01 only added a URL (`aidoku://lookup`), so there is no Aidoku action to pick in Shortcuts, and
the Action Button cannot be bound to it without hand-building an "Open URLs" shortcut. Add a real
App Intent.

New file `Aidoku/App/Intents/ScreenshotLookupIntent.swift`, `@available(iOS 18.0, *)`:

- `struct ScreenshotLookupIntent: AppIntent` with `static var title = "Look Up Screenshot"`,
  `static var openAppWhenRun = true`, and one optional parameter
  `@Parameter(title: "Screenshot") var image: IntentFile?`.
- `perform()`: write `image.data` to
  `FileManager.default.temporaryDirectory.appendingPathComponent("screenshot-lookup.png")`, record a
  pending timestamp, then hand off to `AppDelegate.shared`-style presentation described below and
  return `.result()`. When `image` is nil, do not write a file: the screen opens with its empty state
  or reads the clipboard, exactly as the URL path does.
- Also declare an `AppShortcutsProvider` in the same file so it appears under Aidoku in Shortcuts and
  in Settings > Action Button without building a shortcut by hand:

```swift
struct AidokuAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ScreenshotLookupIntent(),
            phrases: ["Look up a screenshot in \(.applicationName)"],
            shortTitle: "Look Up Screenshot",
            systemImageName: "text.viewfinder"
        )
    }
}
```

The phrase must contain `\(.applicationName)` or the provider is rejected at build time.

Presentation must work from three places, so put it in one function on `AppDelegate`:

- the URL branch (`aidoku://lookup`) — already there,
- the intent's `perform()` when the app is already running,
- `sceneDidBecomeActive` in `SceneDelegate` for a cold launch, reading the pending file.

One entry point, `presentScreenshotLookup(image: UIImage?)`:

- if the top view controller is already the lookup screen, hand it the new image instead of
  presenting a second one,
- otherwise present it (see task 3 for how).

Delete the pending file once it has been consumed, and never present twice for one request.

## 2. The Shirabe hand-off sends the rest of the OCR block

`TextRecognizer.findText(at:in:imageSize:)` returns `text` as the slice **from the tapped character to
the end of the cluster** — that slice is what the deinflection lookup needs, so it is correct for
`performLookup(text:)` and wrong for an external dictionary. Do not change `findText`.

The popup already receives the resolved entries (`lookupEntries`, built by
`PopupView.buildLookupEntries`, each with an `expression` and a `reading`). Use the headword instead:

- in `PopupView.openShirabeLookup()`, derive the term from `lookupEntries.first?["expression"]`, falling
  back to `lookupEntries.first?["matched"]` if an entry has no expression, then to `shirabeLookupTerm`,
  and only then give up;
- trim whitespace and newlines, and keep percent encoding as it is now;
- the reader popup gets the same fix for free, since it is the same view.

For the example he reported (tapping 浦部トオル in a paragraph), the button must open
`shirabelookup://search?w=浦部トオル`, not the paragraph tail.

## 3. The screen does not look like the app

Current state: black background, a pink pill, grey text overlapping the buttons, a bare ✕ in the
corner. Aidoku's own language is a navigation bar with a title and a bar button, group/list styling,
`ContentUnavailableView`-based empty states, and the app's accent tint.

- Present the screen inside a `UINavigationController`: `title = "Look Up"`,
  `navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done)`, presented as a page sheet
  with `modalPresentationStyle = .pageSheet` (and a grabber), so it matches every other Aidoku modal.
  Remove the floating ✕ and the hand-rolled label/stack layout.
- Empty state and "no text found" both use the house `UnavailableView`
  (`Aidoku/App/Common/SwiftUI/UnavailableView.swift`) hosted in a `UIHostingController` child, with
  the action buttons beneath it in a `UIStackView` using `UIButton.Configuration` and the app tint —
  not raw labels floating over buttons.
- Icons: `text.viewfinder` for the empty state, `doc.text.magnifyingglass` for no text found.
- Keep the image/tap layer exactly as it is; it is the part that works. Only the chrome and the
  states change.
- Keep the accessibility label on the image view, and give the Done button a localized label.
- Two new strings at most, added to the base English table only.

## Non-goals

No OCR engine change, no Core ML model, no share extension, no new dependency, no change to the
reader's own popup placement or gestures.

## Report

Files created and edited, the exact intent declaration, how the pending image is written and consumed,
what happens when the intent arrives with no image, and anything you could not confirm.

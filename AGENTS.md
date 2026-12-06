# Rules for an agent working in this fork

This is a personal fork of Aidoku (GPL-3.0). Only the changes described in the card you were given
belong in it.

- **No git commands.** The orchestrator stages, commits and pushes. Never `git add`, `commit`,
  `checkout`, `stash`, `reset` or `push`.
- **No new dependencies.** `hoshidicts` is already there. No OCR runtime, no image library, no
  analytics, no networking additions.
- **Do not change reader behaviour.** The dictionary/OCR path inside the reader must work exactly as
  before; the new screen is an additional host for the same lookup code.
- **Keep the deployment targets** as they are (app 15.0, dictionary code available iOS 18+). Annotate
  new code with `@available(iOS 18.0, *)` rather than raising a target.
- **Swift 5 language mode.** Match the surrounding style: 4-space indent, 120 columns, no
  reformatting of files you did not need to touch.
- **Strings.** The app localises through `*.lproj/Localizable.strings`. Add new keys to the base
  English table only, use `NSLocalizedString`, never machine-translate into other locales.
- **No invented APIs.** Every UIKit, Vision, SwiftUI or project symbol you call must exist in this
  tree or the SDK. If something you need is missing, read the neighbouring code instead of guessing.
- **Licence headers stay.** New files get the same header style as their neighbours, and no existing
  copyright line is removed or reworded.

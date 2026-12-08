# Card 05 — the popup follows the dictionary order

He reordered dictionaries and the popup did not follow. Two causes, one of them in hoshidicts.

## Why it happens

`hoshidicts` sorts with `std::ranges::partial_sort` and its comparator (`src/lookup.cpp`) ranks by
matched length, preprocessor steps, deinflection trace length, exact match, frequency, term score and
`expression == reading`. **Dictionary identity is not in the comparator**, and `partial_sort` is not
stable, so the order the dictionaries were registered in does not survive to the popup.

## 1. Re-group the results in Swift

In `LookupEngine`, after the C++ lookup returns, reorder the results so they follow the dictionary
list:

- the group key is the dictionary title of the result's **first** glossary
  (`term.glossaries.first.dict_name`); a result with no glossaries goes to the end;
- groups are ordered by each dictionary's position in `DictionaryManager.shared.termDictionaries`,
  which is already persisted order and already the order the query is built in;
- titles that are not installed any more go last, keeping their relative order;
- inside a group, keep the engine's order untouched, because that is what ranks the best match for
  that dictionary.

Do it in one place so the reader and the screenshot screen both get it. `DictionaryManager` is
`@MainActor`, and `LookupEngine` is too, so this is a main-actor call either way.

## 2. Make reordering discoverable

`DictionaryListView` already has `.onMove` wired to `dictionaryManager.move(from:to:type:)`, which
persists order and rebuilds the query, but there is no way to enter edit mode. Add an `EditButton()` to
the list's toolbar (`.navigationBarTrailing` next to the plus button).

Check that moving a row inside one of the four sections behaves: `move(from:to:type:)` takes indices
within that section's type, and the `ForEach` passes offsets inside the section, so they should line up.
If a row drag moves the wrong item, fix the offset mapping rather than the manager.

## 4. The external dictionary button follows the profile

He wants the popup's hand-off button to open Pleco on the Chinese profile and Shirabe Jisho on the
Japanese one. Pleco's scheme is documented by its own developer on the Pleco forums:
`plecoapi://x-callback-url/s?q=<term>` opens a search for the term, and
`plecoapi://x-callback-url/df?hw=<term>&sec=dict` opens a specific headword. Use the `s` form, so
homonyms all appear.

- `LookupLanguage` gains the target: Shirabe for Japanese, Pleco for both Chinese cases, each with the
  URL builder (percent-encoded term) and an SF Symbol for the button. Pick symbols defensively: check
  `UIImage(systemName:)` returns non-nil and fall back to `book`, so an unavailable symbol cannot
  produce an invisible button.
- `PopupView`: replace `openShirabeLookup(entryIndex:)` with one `openExternalDictionary(entryIndex:)`
  that builds the URL from the language in effect, and keep using the tapped entry's headword.
- Card 04 added an `allowsShirabeLookup` gate that hides the button for Chinese. That is now wrong:
  the button always shows, and only its target changes. Remove the gate, keep the term.
- `Aidoku/Info.plist`: `LSApplicationQueriesSchemes` must contain both `shirabelookup` and
  `plecoapi`.
- Keep the `shirabe` button kind name in `popup.js`; only the icon and the tap target change. The row
  should not gain or lose a slot.

## 5. Per-language order

Do not add a second ordering. Profiles filter results by language and keep the surviving relative
order, so the Chinese profile leads with whichever Chinese dictionary is highest in the one global
order. State that in the dictionary list footer if a one-line note fits, otherwise leave it.

## Non-goals

No change to the C++ dependency, no second LookupEngine, no reordering UI beyond the edit button, no
OCR change.

## Verify what you can

No Swift toolchain here. Read the edited files end to end, confirm `DictionaryManager.termDictionaries`
and `LookupResult`'s glossary shape exist as used, keep the diff tight, do not touch the pbxproj.

## Report

The exact place the regroup happens, the comparator you used, what happens to a result whose
dictionary is missing, and the edit-button placement.

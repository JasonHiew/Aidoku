# Build state — Aidoku screenshot lookup

Updated 2026-12-08 18:45 MYT.

## Install this (v24 - final)

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-58bd151.ipa`

15,051,281 bytes, sha256 `03eefd6132089c713c046c0f2592de0a062dc703a255e4fc9c2bec3899e9cfe5`, commit `58bd151`,
CI run 49741316244, success.

### v24 - the word stepper in the reader

`WordStepperControl` is shared by the lookup screen and the reader. In the reader it sits at the
bottom centre above the safe area, steps to the word before or after the tapped one through the same
window (converted to the reader's coordinates in both the paged and webtoon views), and hides when
the popup is dismissed or in text overlay mode, which hands over no window geometry.

Swift availability bites twice in this file: a stored property cannot be `@available(iOS 18.0, *)`,
and a property initializer cannot call an iOS 18 function. The stepper is held as `UIView` and built
inside its lazy initializer behind `guard #available(iOS 18.0, *)`.

### v23 - a pitch accent drawn as a kana dot graph

The popup's pitch row was the Yomitan overline style with a [n] label, hard to read beside the word.
Each accent is now the Jiten-style graph: dots at the high and low levels with the connecting line,
the downstep ring, the kana under every mora, and the accent number with its category (平板, 頭高,
中高, 尾高, 起伏). Rendered and checked headlessly in Chromium before the build.

### v22 - a pitch accent dictionary in the recommended list

Wadoku Pitch Accent (`classicsc/wadoku-pitch-dictionary-for-yomitan`) publishes a Yomitan index with a
download URL, so the recommended list's existing download path installs it as a pitch dictionary in
one tap. Kanjium has a valid zip but no index JSON, so it is not offered there.

### v21 - pitch and frequency data survive a profile

A profile lists term dictionaries only, so filtering the pitch and frequency blocks by those titles
hid every pitch accent and frequency rank whenever a profile was active. They come from their own
dictionaries and are left alone. Pitch accent itself needs no code: importing a Yomitan-format pitch
dictionary adds it to the Pitch Dictionaries section and the popup renders the mora chart.

### v20 - one profile for the reader and the lookup screen

The reader called `performLookup` with no language and no titles, so its popup searched every
installed dictionary and Japanese pages were answered by Chinese ones. The coordinator now falls back
to the active profile when the caller passes neither, which leaves the reader's call sites untouched,
and the reader's settings sheet carries the same profile picker as the lookup sheet.

### v19 - no guessed language

An untagged dictionary counted as Japanese, which is how Tuttle, Oxford and Wenlin, three Chinese
dictionaries imported without a tag, were shown as Japanese and seeded into the Japanese profile. A
dictionary's language is now only its own tag or its catalogue entry. `termDictionaryTitles(for:)`
skips untagged dictionaries instead of assuming, the profile editor shows Unspecified rather than
inventing a language, and the profile footer says an untagged dictionary joins no profile until one
is set.

### v18 - a Chinese dictionary cannot reach the Japanese profile

Profiles store titles, and they were seeded while an untagged dictionary counted as Japanese, so a
Chinese dictionary was saved into the Japanese profile and a later tag never removed it. The filter
used to be computed from tags on every lookup, which is why this read as a regression.

- Profiles are seeded, filled and extended from `DictionaryManager.resolvedLanguage`, which never
  assumes Japanese for an untagged dictionary.
- `DictionaryProfileStore.reconcile(title:language:)` runs when a dictionary is retagged and moves the
  title out of the families it left and into the ones it joined.
- `repairSeededFamiliesIfNeeded()` runs once (flag `Dictionary.profileFamilyRepair`) and drops titles
  whose dictionary is gone or is really in another family. Deliberate cross-family picks are lost once.
- Frequency and pitch rows are filtered by the profile as well, since that is where a Chinese
  dictionary's name could still show on a Japanese entry.

### v17 - the stepper the popup cannot swallow

The popup is hosted in a transparent full-screen container added above the screen and it reads any
tap as outside, so the first press on a stepper button only dismissed it. The stepper is raised above
the popup on every layout, and it is two 44 point Liquid Glass capsules with 12 points between them,
the same material as the close and settings buttons, instead of one blurred bar with 22 point targets.

### v16 - the tapped copy, and word stepping

The highlight searched from four characters before the tap whatever the match length was, so a
one-character match landed on an identical earlier word (the second 等 resolved to the first). The
search now starts at the earliest position a match containing the tap could begin, which for one
character is the tap itself.

A fixed stepper at the bottom centre of the lookup screen walks to the previous and next word using
the last lookup's window rects, so a Chinese sentence can be read word by word. It is anchored to the
screen, not the popup, and dims an arrow when there is nothing to step onto.

### v15 - profile rows without chevrons

A NavigationLink in a list row makes the list draw its own disclosure chevron, so the row showed one
in the middle (the custom one) and one at the edge (the system one). The row now follows the Wi-Fi
settings pattern: tapping it makes the profile active, and a trailing info button opens the editor
through the list's activation link. The editor replaces its checkmark-as-a-field row with an "In use"
label or a "Use This Profile" button. Mac compile gate at `8dcab94`, the last commit touching code:
`** BUILD SUCCEEDED **`, zero errors.

### v14 - the branch reviewed end to end

Two independent reviews of the whole branch, 42 commits, produced 30 findings; the code fixes are in
`41f47b6`, `ebf5c62`, `c34f39c` and `8dcab94`, and `a063140` is comments, strings and docs only.

- Ranking prefers the word that ends furthest past the tap, so 日本人 beats 本人 for a tap on 本, and the
  covering winner is pinned first after the dictionary regroup so the popup, cloze and highlight agree.
- The profile filter runs before ranking, so a compound from an excluded dictionary cannot crowd out
  the single-character fallback. A stale profile falls back to its language; an empty profile answers
  with nothing, as the footer says.
- The reader passes no language and no titles and keeps the engine's own order again.
- The window slice is built from the OCR character list, the prefix is capped at the lookback, the
  highlight is searched from the tap and drawn from converted window rects.
- The recogniser is published only after analysis finishes; a cold launch no longer consumes the
  screenshot before it has a window; a repeat request carries its own autoPaste; the settings row no
  longer reads the clipboard.
- The Cantonese retag is a one-time migration; only term dictionaries show a language picker; a
  catalogue download joins the profiles of its language; one catalogue download at a time.
- The lookup trace is behind "Show Lookup Trace" in the AA sheet, off by default.

### v13 - dictionary profiles

A profile is a name, one lookup language, and the exact term dictionaries allowed to answer. Lookup
results are filtered by those titles, so a Traditional or Cantonese dictionary cannot reach a
Simplified lookup through the family rule. The active profile writes its language to
`Dictionary.lookupLanguage`, so OCR and the popup hand-off button follow it.

Seeded on first use as Japanese, 简体中文 and 繁體中文 from the tags already installed. Switch from
Settings → Dictionaries (tap a row) or from the AA sheet in the screenshot screen; the chevron on a
row opens the editor, where each installed dictionary is a toggle. A profile with nothing switched on
falls back to the language filter rather than answering with nothing.

### v12 — a tap on the first character of a word resolves the word

`lookupCovering` bailed out at `guard anchor > 0`, so a tap on the first character of a word fell
back to the plain prefix lookup. That keeps every prefix match, and results are then regrouped by
dictionary order: 首页 comes from Wenlin, 首 from Tuttle, so with Tuttle above Wenlin the popup led
with 首. The covering rule now runs for every Chinese and Cantonese window, including anchor 0, and
drops a one-character candidate when a real word covers the tap.

The highlight was drawn with `charRects.prefix(matched.count)` while `charRects` only started at the
tapped character, so it landed on the tapped character and the ones after it. The lookup window now
carries `windowRects`, one rect per window character including the prefix, and the highlight starts
where the matched word starts.

The screenshot screen prints `win=<window> anchor=<n> → <matched> [<expression>]` for five seconds
after a lookup, so a wrong resolution can be reported as a screenshot instead of a description.

### v11 — Cantonese is its own profile

CC-Canto was tagged Traditional Chinese, so its Jyutping entries could lead a Mandarin lookup
(observed on 也不 as jaa5 bat1). Cantonese is now a separate family: it answers only from dictionaries
tagged Cantonese, and the catalogue tags CC-Canto accordingly. An install carrying the old
Traditional tag is corrected on load, so no retagging is needed.

### v10 — Chinese lookups find the word the tap is inside

hoshidicts only resolves prefixes of the string it is given, so a tap in the middle of 经济 handed it
济 and nothing before it. For a Chinese profile the engine is now called once per start position up to
four characters before the tap, and a candidate counts only when its match reaches past the tapped
character; a single-character match stands only when no word covers the tap. Verified against the real
engine on the Mac with CC-CEDICT: 中华人民共和国的经济 tapped at 经 gives 经济, 经济论坛 tapped at 济
gives 经济, 社会主义经济 tapped at 经 gives 经济, and 世界经济论坛 tapped at 世 still gives the full
term. Japanese is untouched.

Known limit: the back-window comes from the tapped cluster only, so an OCR split between clusters
cannot be crossed.

### v9 — Chinese profiles that were starved

The profile filter compared the exact language tag. Dictionaries imported before the tags existed have
no tag and count as Japanese, so with one dictionary tagged Traditional, the Simplified profile matched
nothing, the filter emptied the result set, and the popup never appeared. Now:

- profiles match the script **family**, so every Chinese dictionary answers both Chinese profiles;
- an untagged dictionary is recognised from the catalogue release url its index recorded, so a
  pre-v8 install needs no re-download;
- glossary names are compared without the release date in brackets, which catalogue titles carry;
- an empty filter falls back to the unfiltered results, so a lookup always produces a popup.

## What is in v8

- **Language tags per dictionary.** Japanese / Simplified Chinese / Traditional Chinese, set from a
  dictionary's info sheet. Catalogue imports are tagged automatically; a manual import stays untagged
  and counts as Japanese.
- **Profiles.** A lookup only shows results whose dictionary matches the active language. Filtering
  happens after the query, so switching costs nothing and the reader keeps every dictionary. A
  shortcut passes a language through the intent's Language parameter, and `aidoku://lookup?lang=zh-Hans`
  does the same for the URL route.
- **Order.** Results are regrouped by dictionary to follow the list order, because hoshidicts' own
  comparator ignores which dictionary an entry came from. `EditButton()` lets the list be dragged.
- **Pleco.** The popup's hand-off button opens `plecoapi://x-callback-url/s?q=` for Chinese and
  `shirabelookup://search?w=` for Japanese. Both schemes are declared.
- **Chinese dictionary catalogue** in Settings → Dictionaries: CC-CEDICT, 萌典 國語辭典,
  漢語大詞典 light, CC-Canto.
- Liquid Glass chrome on the lookup screen (close, AA, title).

## Shortcuts

- Japanese profile: Take Screenshot → Look Up Screenshot (Language: Japanese)
- Chinese profile: Take Screenshot → Look Up Screenshot (Language: Simplified Chinese)
- Fallback route: Take Screenshot → Copy to Clipboard → Open URLs `aidoku://lookup?lang=zh-Hans`

## Verified in the artifact

`LSApplicationQueriesSchemes` has `shirabelookup` and `plecoapi`; the binary carries both URL builders
and the CC-Canto catalogue URL; the App Shortcut metadata is present.

## Not verified on device

Language filtering end to end, the regrouped popup order, Pleco opening, and imported Chinese
dictionaries answering once their tags are set.

## Where the work is

- Repo: `JasonHiew/Aidoku`, private, branch `feature/screenshot-lookup`
- Local tree: `~/workspace/aidoku-ocr`
- Cards: `docs/spec/card-01` … `card-05`
- pi runs and CI numbers: `docs/experiment/metrics.md`
- Rules for an agent in this tree: `AGENTS.md`
- Private-repo macOS runners bill at $0.062/min against the plan's included compute, so batch changes
  before pushing rather than building per commit.

## Builds

| version | commit | what | IPA |
|---|---|---|---|
| v24 | `58bd151` | word stepper in the reader | `aidoku-ocr-58bd151.ipa` (only copy kept) |
| v23 | `7be1985` | pitch accent dot graph with kana | deleted 16 Dec |
| v22 | `e28ecde` | Wadoku pitch accent in recommended dictionaries | deleted 9 Dec |
| v21 | `cf4e994` | pitch and frequency data kept with a profile active | deleted 9 Dec |
| v20 | `31bdd40` | reader follows the active profile | deleted 9 Dec |
| v19 | `38a0126` | no guessed language, Unspecified in the editor | deleted 9 Dec |
| v18 | `6285218` | profile family repair, retag reconcile, frequency filter | deleted 9 Dec |
| v17 | `5426ca5` | stepper above the popup, glass capsules | deleted 9 Dec |
| v16 | `77b5eb4` | tapped-copy highlight, word stepper | deleted 9 Dec |
| v15 | `4f5360e` | Wi-Fi settings pattern for profile rows | deleted 9 Dec |
| v14 | `a063140` | branch-wide review fixes | deleted 9 Dec |
| v13 | `237bede` | dictionary profiles with per-profile dictionaries | deleted 9 Dec |
| v12 | `83b9191` | anchor-0 covering rule, highlight over the word, trace chip | deleted 9 Dec (space) |
| v11 | `fc459f2` | Cantonese profile, CC-Canto retag | deleted 9 Dec (space) |
| v10 | `a78983a` | Chinese covering lookup (tap inside a word) | deleted 9 Dec (space) |
| v9 | `5cc8dd3` | family profiles, tag backfill, empty-filter fallback | deleted 9 Dec (space) |
| v8 | `1592547` | profiles, order, Pleco, CC-Canto | `aidoku-ocr-1592547.ipa` (rollback) |
| v6 and earlier | | Chinese lookup, AA sheet, catalogue, pinch zoom, OCR cluster order, Shirabe headword | deleted |

## Known rough edges

- Mining a card from the lookup screen still writes an empty source/manga/chapter identity.
- Vision remains the OCR engine; a Core ML manga pack (measured CER 1.1% vs 18.7% for Vision on manga
  pages) is the next quality step and is not in any build yet.
- The profile decides the lookup language, so a screenshot of Japanese text taken while a Chinese
  profile is active is recognised as Chinese. Switch profile, or use a shortcut with `lang=ja`.

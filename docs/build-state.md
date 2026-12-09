# Build state — Aidoku screenshot lookup

Updated 2026-12-08 18:45 MYT.

## Install this (v13)

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-237bede.ipa`

15,032,300 bytes, sha256 `b71f8ea621222f7f17b7be518251e4a4e92287cdd4d4f696bdc4beeadfa9c1b9`, commit `237bede`,
CI run 48216852221, success. Installs over v12 as an upgrade. Mac compile gate at the same commit:
`** BUILD SUCCEEDED **`, zero errors.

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
| v13 | `237bede` | dictionary profiles with per-profile dictionaries | `aidoku-ocr-237bede.ipa` (only copy kept) |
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

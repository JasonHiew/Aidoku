# Build state — Aidoku screenshot lookup

Updated 2026-12-08 18:45 MYT.

## Install this (v9)

`https://dokku.tail3360e.ts.net:8443/static/aidoku-ocr-5cc8dd3.ipa`

14.97 MB, sha256 `f2529d11b950668d12cb604967c909ded36efa2591bae6674cac0fc5e9cbf6f2`, commit `5cc8dd3`,
CI run 48071185700, 17m41s, success. Installs over v8 as an upgrade.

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
| v9 | `5cc8dd3` | family profiles, tag backfill, empty-filter fallback | `aidoku-ocr-5cc8dd3.ipa` |
| v8 | `1592547` | profiles, order, Pleco, CC-Canto | `aidoku-ocr-1592547.ipa` (rollback) |
| v6 and earlier | | Chinese lookup, AA sheet, catalogue, pinch zoom, OCR cluster order, Shirabe headword | deleted |

## Known rough edges

- Mining a card from the lookup screen still writes an empty source/manga/chapter identity.
- Vision remains the OCR engine; a Core ML manga pack (measured CER 1.1% vs 18.7% for Vision on manga
  pages) is the next quality step and is not in any build yet.
- The lookup language decides the profile, so a screenshot taken of Japanese text while the Chinese
  profile is active will recognise Chinese instead.

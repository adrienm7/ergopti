<!-- apps/ergoptia/docs/design/dictionary-autocorrect.md -->

# Dictionary autocorrection and word completion

A third text layer next to the hand-written hotstring catalogues and the AI
predictions: offline, driven by word lists, the same engine as the phones. It
corrects a finished word from the words before it, offers how the word being
typed ends, and learns the user's own words. It is off by default on Windows,
macOS and Linux.

## Sources and licenses

| Language | Words                                   | Frequencies                         | SPDX of the shipped file | Size   |
| -------- | --------------------------------------- | ----------------------------------- | ------------------------ | ------ |
| fr       | Lexique 4.10, 165,513 single-word forms | Lexique 4.10 `11_FreqOrtho`         | CC-BY-SA-4.0             | 2.5 MB |
| en       | 12dicts 2of12inf, 81,883 words          | OpenSubtitles 2018 (FrequencyWords) | CC-BY-SA-4.0             | 1.1 MB |

- Lexique is already an accepted source (`packages/analysis/corpus/catalog/common/register.json`):
  word forms and subtitle frequencies in one table, license read in the
  archive's README. Its 33 MB table is not committed; the build pins it by
  SHA-256 and the raw download lives in the gitignored `.scratch/`.
- Lexique writes « oe » where French writes « œ »: the build restores it (cœur,
  œil, œdème) and leaves moelle or coexister, so `coeur` is corrected to `cœur`.
- 12dicts is public domain; the AGID notice its inflections carry ships beside
  the dictionary (`en_agid_licence.txt`). The OpenSubtitles counts are already
  in the repository and only rank the 12dicts words: a subtitle typo never
  becomes a word.
- Rejected: the LibreOffice/Hunspell dictionaries. French (Dicollecte) is
  MPL-2.0 and English (SCOWL) permissive, both redistributable, but they carry
  no frequencies and store stems plus affix rules: the drivers would need an
  affix expander (AutoHotkey included) and a second frequency source.
- German, Spanish, Italian, Portuguese and Dutch come from the free lists and
  texts that `catalog/languages/words_sources.json` records.

Every record (inputs, SHA-256, SPDX, attribution) is in
`packages/features/dictionary/catalog/common/dictionaries/sources.json`; `NOTICE.txt` beside the
files gives the attribution CC BY-SA requires.

## The word lists

`tools/build/build-dictionaries.cjs` writes one UTF-8 text file per language:
every word (`@lexicon`), the frequent ones by zipf10 (`@frequent`), the accents
that are restored without doubt (`@accents`) and the frequent words by their
first letters (`@completions`). They are sources: the word files a release
publishes, the npm package and the advice of the hotstring import are built from
them, and no computer ships them. `charset.txt` (lower, upper, base letter) is
the single source of case and accent folding.

## The word files

A release publishes one packed file per language (`word_downloads.json`), the
same for the phones and the computers. The driver downloads those of the
languages offered and typed, checks size and SHA-256, and keeps them in its cache
folder. A build that no release publishes downloads nothing. A failed download is
asked for again every `word_files_retry_ms`, as long as the language is written.

Until every language offered or typed is loaded, the layer corrects nothing and
completes nothing (decided by the maintainer on 2026-12-29): a word of a language
without its words would be taken for a mistake. Under the languages, the menu
names those whose words still come and those this version has no words for.

Loading never blocks the boot: it starts after « ready », when the layer is on,
a slice per loop turn on macOS and Linux and in the host's process on Windows.

## The engine

One Lua port of the phones' engine, `packages/features/dictionary/src/common/engine/words/`,
held to the phones' shared cases (`npm run test:word-context`,
`test:word-engine-host`). It is the computers' engine for 2.0; a Rust core that
passes the same cases replaces the Lua, Java and Swift ones later.

- **Where it runs.** In the driver's own Lua on macOS and Linux. On Windows in
  `words_host.exe` (`platform/script_native/words_host.c`, Lua 5.4.6), started by
  `words_host.ahk` and asked on a named pipe with one line per request. A host
  that stops is started again later, at the pace of the downloads.
- **What each driver keeps.** Its layer (`dictionary_layer.lua`, `layer.ahk`)
  decides when the engine is asked and how its answer is typed.
- **How much it dares.** `constants.toml [words] strength`, the phone's default.
- **Which keys are neighbors.** Those of the layout in use
  (`word_keyboards.json`); an unknown layout gives none.

## Correction

Asked only at a word end (an end character the hotstring engine did not
consume), for the letters typed since the word started. An apostrophe (`'`,
`’`) is not a word end for the layer (`jusqu'` would be « corrected »), nor
are Enter and Tab, which submit or move the focus before the driver could
correct anything.

The engine judges the word from the words before it and leaves alone a word of
any language offered or typed. The correction keeps the capitals typed.

The correction is sent as a hotstring of the autocorrection kind: same burst
(erase the word, type the correction, then the end character), same Backspace
undo, same typing ledger. It is typed at the end character on macOS and Linux. On
Windows it is typed on a later turn, only if nothing was typed since and the field
is the same, so the key itself never waits for the engine.

## Completion

On each letter of a word, the engine's best ending, if it has one. It is
shown in a bubble the driver already draws while it types, and accepted with
Tab, the key that accepts an AI prediction; any other key hides it. Windows
uses the hotstring preview bubble (its prediction tooltip belongs to the AI
bridge, which does not run with the AI off), macOS the prediction tooltip
(its bridge and prediction engine run inside the keymap with the AI off) and
Linux the prediction overlay, which the daemon owns whether or not the AI is
on; the layer drives each
directly, so completion works without any AI configured, and it never covers
nor accepts an AI offer. Accepting erases the typed prefix only when its accents differ
(`evene` → `événement`), otherwise it types the missing letters.

## Learning

A word left as typed is learned while `hotstrings.dictionary.learn` is on, as it is
at first, with completion alone on too. A correction taken back with Backspace
makes the word typed a word, whatever that switch says. Both stay in
`dictionary/learned_words.txt` of the configuration folder. Nothing typed in a
secure field, an excluded application or a private expansion is read.

## Languages

- `hotstrings.dictionary.languages` (default `["fr"]`): the languages whose words
  the layer may produce, among those of `word_downloads.json`.
- The languages typed (`hotstrings.typed_languages`, `typed_languages_apps`), of
  every application: a word of any of them is never corrected.
- A typed language no release has words for keeps the layer silent, everywhere:
  the menu names it.

## Safety and priority

- Hotstrings win: the layer is asked only when no hotstring fired on that key
  and no hotstring preview is shown; an AI prediction on screen also wins
  over a completion.
- Never in a secure field or secure application (each driver's existing
  secure-field detector), nor in an application of
  `packages/features/dictionary/catalog/common/excluded_apps.json` (terminals and code editors,
  per OS), nor in an application of `hotstrings.dictionary.disabled_apps`.
- Never inside a word the driver did not see start (unknown word start, a
  buffer reset mid-word), never on a word longer than the buffer.
- Undo is the hotstring Backspace undo: one Backspace right after the
  correction restores the typed word and its end character.

## Settings and menu

Manifest section `hotstrings.dictionary`: `autocorrect` and `completion`
(features, default off), `learn` (setting, default on), `languages` (setting, enum of the languages with words),
`disabled_apps` (setting, per application identity as the other per-app
lists). Tray: Hotstrings › « Dictionnaire » with the three switches, a check
per language and « Désactiver dans <application> » for the window in front.

## Measurements

The engine alone, French offered and English typed, 14 phrases, on 2026-12-29 in a
Linux cloud container that ran a test suite meanwhile. Budget: `[logger]
hotpath_slow_ms = 5`.

| Measure                    | macOS engine (Lua 5.4) | Linux engine (LuaJIT) |
| -------------------------- | ---------------------- | --------------------- |
| Load fr + en (after ready) | 586 ms                 | 215 ms                |
| Memory                     | 21 MB                  | 19 MB                 |
| Correction, median / 95 %  | 0.8 / 6.1 ms           | 0.5 / 2.2 ms          |
| Completion, median / 95 %  | 0.7 / 1.9 ms           | 0.4 / 1.2 ms          |

A correction runs once per word end; the slowest are words with a wrong letter. On
Windows the engine runs in its own process: the key only queues the request.

## Known limits

- Lexique keeps frequent subtitle spellings as words (`ca`): the layer
  leaves them alone; the French autocorrection catalogue owns those.

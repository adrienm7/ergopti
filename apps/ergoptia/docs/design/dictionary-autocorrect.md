<!-- apps/ergoptia/docs/design/dictionary-autocorrect.md -->

# Dictionary autocorrection and word completion

A third text layer next to the hand-written hotstring catalogues and the AI
predictions: offline, deterministic, driven by word dictionaries. It corrects
a finished word that is not a word of any language the user types, and offers
the most frequent word that starts with the letters being typed. It is off by
default on Windows, macOS and Linux.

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
- de, es and it use the same format; their only lists in the repository are
  the noisy 50k subtitle tables, so they wait for a curated word list.

Every record (inputs, SHA-256, SPDX, attribution) is in
`packages/features/dictionary/catalog/common/dictionaries/sources.json`; `NOTICE.txt` beside the
files gives the attribution CC BY-SA requires.

## Format and load cost

`tools/build/build-dictionaries.cjs` writes one UTF-8 text file per language
(`.txt`: the Windows bundle drops `*.tsv`). Everything that does not depend on
what the user types is decided at build time:

- `@frequent`: words of zipf10 ≥ 30 (once per million words or more), grouped
  by zipf10. These are the only words a correction or completion may produce,
  and the only part hashed at load (22k fr, 17k en).
- `@lexicon`: every word, one line per first-two-letter shard, kept as one
  string and searched with a plain find (about 1 µs per check). Splitting a
  shard into a set on first use cost up to 49 ms under LuaJIT for the largest
  French shard (`dé`, 116 kB) on the keystroke that first needed it.
- `@accents`: folded spelling → accented word, only where the accented form
  is at least zipf10 20 and ten times as frequent as any other form of the
  same key (`événement` / `évènement` is ambiguous and absent).
- `@completions`: the 30,000 most frequent words of at least five letters,
  bucketed by their first three folded letters, in frequency order.

`charset.txt` (lower, upper, base letter) is the single source of case and
accent folding; `keyboard_neighbours.txt` is generated from Ergopti's base layer
on the ISO geometry of `physical_keys.json`; `constants.toml` holds every
threshold and cost, read by the build and the three drivers.

Loading never blocks the boot: a driver loads the dictionaries only when the
layer is switched on, after « ready », on its own timer turn; the hotstring
engine never waits for it.

## Correction

Asked only at a word end (an end character the hotstring engine did not
consume), for the letters typed since the word started. An apostrophe (`'`,
`’`) is not a word end for the layer (`jusqu'` would be « corrected »), nor
are Enter and Tab once typed: they submit or move the focus, so the word is
corrected before the key arrives (see Settings and menu).

1. Refuse a word with a character outside the charset (digit, apostrophe,
   emoji), a mixed case (`iPhone`), fewer than 3 letters, or a word that exists
   in any guard language (see Languages).
2. Accent restoration: the folded typed word looked up in `@accents`
   (`tres` → `très`, `interessant` → `intéressant`).
3. One edit (Damerau: deletion, insertion, substitution, transposition) from
   4 letters up, over the candidate languages' alphabets. Score = zipf10 of the
   candidate − cost: 5 for a substitution between keys touching on Ergopti or
   between two forms of one letter, 5 for a transposition, 5 for a doubled
   letter added or dropped, 15 otherwise. The best must reach zipf10 30 and
   beat the second by 10, or nothing happens (`chein`: chien / chemin).
   A word stopped before its end is left alone: the most frequent longer word it
   starts competes at a cost of 15 (`bonj` stays, `toujour` gives `toujours`).
4. The output keeps the typed case shape (lower, Title, UPPER).

The correction is sent as a hotstring of the autocorrection kind: same burst
(erase the word, type the correction, then the end character), same
Backspace undo window, same typing ledger. Ties are impossible: the margin
rule or the code-point order decides.

## Completion

On each letter, with at least 3 letters typed: the first word of the bucket
whose folded form starts with the folded prefix and adds at least 2 letters,
in the language where it is most frequent, unless the prefix is itself a word
at least as frequent (`pour` offers nothing, `pourq` offers `pourquoi`). It is
shown in a bubble the driver already draws while it types, and accepted with
Tab, the key that accepts an AI prediction; any other key hides it. Windows
uses the hotstring preview bubble (its prediction tooltip belongs to the AI
bridge, which does not run with the AI off), macOS the prediction tooltip
(its bridge and prediction engine run inside the keymap with the AI off) and
Linux the prediction overlay, which the daemon owns whether or not the AI is
on; the layer drives each
directly, so completion works without any AI configured, and it never covers
nor accepts an AI offer. Accepting erases the typed prefix only when its accents differ
(`evene` → `événements`), otherwise it types the missing letters.

## Languages

- `hotstrings.dictionary.languages` (default `["fr"]`): the candidate
  languages, those whose words the layer may produce.
- Guard languages: the candidates plus the languages typed in the window in
  front (`hotstrings.typed_languages`, per application
  `typed_languages_apps`). A word of any guard language is never corrected.
- A typed language with no dictionary (de, es, it today) leaves its words
  unrecognizable, so autocorrection is off in that window; completion, which
  changes nothing without the user's key, stays on.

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
  correction restores the typed word and its end character, except an Enter.

## Settings and menu

Manifest section `hotstrings.dictionary`, whose rows and defaults are the phone's
except the first, off until the maintainer decides otherwise:

| Leaf            | Row                                            | Default  |
| --------------- | ---------------------------------------------- | -------- |
| `correct`       | typed (`auto`), only offered (`offer`), `off`  | `off`    |
| `correct_send`  | the last word, before Enter, Tab or a shortcut | on       |
| `grammar`       | agreements, once the next word is known        | on       |
| `completion`    | the end of the word, in the bubble             | off      |
| `learn`         | the words typed often, on this computer alone  | on       |
| `learn_times`   | uses before a word is offered: 1, 2, 3 or 5    | 2        |
| `learn_next`    | the word that usually follows, after a space   | on       |
| `words_bold`    | how sure a correction must be                  | `normal` |
| `words_mild`    | no coarse word is offered or typed             | off      |
| `languages`     | a check per shipped language                   | `["fr"]` |
| `disabled_apps` | « Désactiver dans <application> »              | none     |

The ids of the rows, what they write and what they show come from one place per
language: `src/common/engine/menu_rows.lua` for macOS and Linux,
`dictionary/menu_rows.ahk` for Windows. Migration 33 turns the former
`autocorrect` switch into `correct` (`auto` or `off`). What the choices mean is in
`src/common/engine/choices.lua` and its twin `src/windows/engine/choices.ahk`.
Turning `learn` off stops the learning at once and keeps the words learned; what the
user typed often comes before the other words, and `words_mild` hides its coarse ones too.

### Before Enter, Tab and the shortcuts that send

Nothing can be erased once a line is sent, so the key waits for the correction:

- The driver holds the key back only when `correct_send` is on, a word is being
  ended, no trigger, preview nor completion wants the key, and the application
  and the field allow it. Everywhere else the key keeps its native path.
- macOS and Linux ask the engine at once. Windows asks its host and waits at most
  `[adapters] word_host_send_wait_ms`; without an answer the key goes alone.
- Backspace right after Enter gives the word back as it was typed, never the
  Enter: typing it again could send the text. After Tab or a shortcut the field is
  another one, so nothing is given back.

### What a text says about itself

- A letter erased twice at the same place then typed again is meant: the engine
  no longer corrects that word there.
- The start of an address, a site or a path (`/`, `\`, `@`, `_`) keeps its letters.
- Mistakes are weighed by the neighbors of the keys in use: the layout the driver
  types when it is listed in `word_keyboards.json`, else what each key of the
  system's own layout types now. A layout of the driver that is not listed gives no
  neighbor rather than a guess.

## Cross-driver sharing

macOS and Linux run `packages/features/dictionary/src/common/engine/` (charset, store, engine).
Windows runs the AutoHotkey port `packages/features/dictionary/src/windows/engine/dictionary.ahk`
over the same data files. `packages/features/dictionary/tests/common/unit/dictionary_vectors.json`
holds the decisions against the shipped dictionaries, read by
`common/tests/lua/hotstrings/dictionary_contract.lua` (both Lua runners) and
the AutoHotkey test, so the three drivers correct and complete identically.

## The word engine shared with the phones

The dictionaries above judge a word alone. The phones' engine judges it from the
words before it, in seven languages, and learns; the computers run it as one Lua
port, `packages/features/dictionary/src/common/engine/words/`, held to the
phones' shared cases (`npm run test:word-context`, `test:word-engine-host`). This
port is the computers' engine for 2.0; a Rust core that passes the same cases
replaces the Lua, Java and Swift ones later.

| Port  | Where                                                   | Who runs it         |
| ----- | ------------------------------------------------------- | ------------------- |
| Java  | `packages/features/dictionary/src/android/engine/`      | Android             |
| Swift | `packages/features/dictionary/src/ios/engine/`          | iOS                 |
| Lua   | `packages/features/dictionary/src/common/engine/words/` | the three computers |

- **Words.** A release publishes one packed file per language
  (`word_downloads.json`). The driver downloads those of the languages offered
  and typed, checks size and SHA-256, and keeps them in its cache folder. A build
  that no release publishes downloads nothing. A failed download is asked for
  again every `word_files_retry_ms`, as long as the language is written.
- **What the menu says.** Under the languages, one line names those whose words
  still come and one those this version has no words for: until neither shows a
  language written, nothing is corrected.
- **Who answers.** The engine, once every language offered or typed is loaded;
  the dictionaries above until then, and always in a build without words.
- **Where it runs.** In the driver's own Lua on macOS and Linux. On Windows in
  `words_host.exe` (`platform/script_native/words_host.c`, Lua 5.4.6), started by
  `words_host.ahk` and asked on a named pipe with one line per request.
- **When a correction is typed.** At the end character on macOS and Linux, and
  before Enter, Tab or a sending shortcut on the three. On
  Windows on a later turn, only if nothing was typed since and the field is the
  same, so the key itself never waits for the engine.
- **Learning.** A word left as typed is learned while `hotstrings.dictionary.learn`
  is on, as it is at first, with completion alone on too. A correction taken back
  with Backspace makes the word typed a word, whatever that switch says. What the
  engine learned lasts until the driver stops. Words typed often and words the user
  kept are held on this computer by `learned_owner.lua` and `learned_words.ahk`, in
  a file sealed for the account: the layer never sends them for a correction, offers
  them first, and tells the engine what the user forgets. Nothing typed in a secure
  field, a private window, an excluded application or a private expansion is learned.

## Retiring the dictionaries

The older engine (`src/common/engine/init.lua`, `store.lua`, `charset.lua`, and
`src/windows/engine/dictionary.ahk`) goes once the new one really answers on the
three computers. One fact blocks it today: no published release holds the word
files, so no computer can load them and the older engine is the only one that
answers for a user.

Once a release publishes the files and a real Windows PC, Mac
and Linux machine each corrected, completed and learned a word:

1. Read the languages of the menu from the published word files instead of the
   dictionaries' `sources.json`: seven languages instead of two, each row saying
   when its words are still coming.
2. Move the application exclusion list and the ledger names out of the older
   engine: typography, the magic key and the layers read them there.
3. Make the layers ask the word engine alone, and silent until the words are
   here. Remove the load job, the guard languages and the timing segment.
4. Delete the older engine, its Windows port, `keyboard_neighbours.txt`, the
   `[correction]` and `[completion]` thresholds, their generators, vectors and
   tests, and the shipped lists where the npm package does not publish them.

## Measurements

Taken on 2026-12-06 on the maintainer's machine while other worktrees ran
their suites; this CPU runs Lua about five times slower than a typical
laptop, so read them as upper bounds. Budget: `[logger] hotpath_slow_ms = 5`.

| Measure                              | Windows (AHK) | macOS (Lua 5.4) | Linux (LuaJIT) |
| ------------------------------------ | ------------- | --------------- | -------------- |
| Load fr + en (after ready, off boot) | 465–475 ms    | 795 ms          | 355–415 ms     |
| Memory                               | +12 MB        | n/m             | ≈ 18 MB heap   |
| Correction, accent hit               | 0.7–0.85 ms   | 0.03 ms         | 0.03 ms        |
| Correction, one edit, 7–8 letters    | 4.2–4.8 ms    | 3.3–4.4 ms      | 1.7–2.3 ms     |
| Correction, miss                     | 3.5–4.7 ms    | 4.5 ms          | ≈ 2.6 ms       |
| Completion, per letter               | 0.1–0.4 ms    | ≈ 0.04 ms       | 0.02–0.06 ms   |

A correction runs once per word end. Long French words with two languages
selected reach 6.7 ms on Windows here; each driver logs a slow call under
its own hot-path segment.

The engine of the words in context looks for two mistakes in one word in about
2 ms at the 99th percentile in Lua 5.4, 0.7 ms at the median; its figures are in
[Words in context](../../../../packages/features/dictionary/docs/word-context.md).

## Known limits

- Lexique keeps frequent subtitle spellings as words (`ca`): the layer
  leaves them alone; the French autocorrection catalogue owns those.
- Two edits and real-word errors (`ces` for `ses`) are out of scope: they need
  context, which is the AI layer's job.

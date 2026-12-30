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
  `lua_host.exe` (`platform/script_native/lua_host.c`, Lua 5.4.6), started by
  `words_host.ahk` and asked on a named pipe with one line per request. A host
  that stops is started again later, at the pace of the downloads.
- **What each driver keeps.** Its layer (`dictionary_layer.lua`, `layer.ahk`)
  decides when the engine is asked and how its answer is typed.
- **How much it dares.** `words_bold`, whose three steps and default are the phone's.
- **Which keys are neighbors.** See « What a text says about itself ».

## Correction

Asked only at a word end (an end character the hotstring engine did not
consume), for the letters typed since the word started. An apostrophe (`'`,
`’`) is not a word end for the layer (`jusqu'` would be « corrected »), nor
are Enter and Tab once typed: they submit or move the focus, so the word is
corrected before the key arrives (see Settings and menu).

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
makes the word typed a word, whatever that switch says. What the engine learned
lasts until the driver stops. Words typed often and words the user kept are held on
this computer by `learned_owner.lua` and `learned_words.ahk`, in a file sealed for
the account: the layer never sends them for a correction, offers them first, and
tells the engine what the user forgets. Nothing typed in a secure field, a private
window, an excluded application or a private expansion is learned.

### The words of the statistics

While the typing statistics are on and endings are offered, the words they counted
over the last days are offered too, once written as many times as `learn_times`
says. They are read one day a turn, after a pause in the typing, and
`counted_words.lua` keeps them in memory only: no setting, no file. Turning the
statistics off or erasing some lets every one of them go before the next answer.

A counted word never decides a correction: the statistics count mistakes as they
are typed. One that reads as a mistake of a known word is never offered, nor is a
word the user forgot. The statistics already leave out secure fields, private
windows and excluded applications.

macOS and Linux read them with `statistics_words.lua`, Windows with
`statistics_words.ahk`, which hands each day to the engine's process. The phones
keep no count of words apart from what they learn: their engine already offers it.

Over the first four fifths of each held-out text and measured on the rest, the
letters saved go from 23.1 % to 23.5 % in French and from 19.3 % to 20.0 % in
English; an answer takes 1.0 ms instead of 0.8 ms (LuaJIT, Linux cloud container,
2026-12-30).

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
| `languages`     | a check per language with words                | `["fr"]` |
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

### Words in context

The engine ranks each word from the words before it, as the phones do.
[Words in context](../../../../packages/features/dictionary/docs/word-context.md)
says how it works. It is written three times:

| Port  | Where                                                   | Who runs it         |
| ----- | ------------------------------------------------------- | ------------------- |
| Java  | `packages/features/dictionary/src/android/engine/`      | Android             |
| Swift | `packages/features/dictionary/src/ios/engine/`          | iOS                 |
| Lua   | `packages/features/dictionary/src/common/engine/words/` | the three computers |

- **For 2.0, the Lua port is the engine of the computers**: Lua 5.4 on macOS,
  LuaJIT on Linux, the resident host `lua_host.exe` on Windows, asked on a named pipe.
- **Later, one Rust core replaces Lua, Java and Swift.** It takes over a
  system once it passes the same shared cases there; until then, a rule changes
  in Java first, then in the two others.
- The shared cases are `packages/features/dictionary/tests/android/unit/context.cases.json`
  and the questions drawn from texts kept aside. `npm run test:word-context`
  asks them to every port and fails on the first answer that differs from Java's.

## Measurements

The engine alone, French offered and English typed, 14 phrases, on 2026-12-30 in a
Linux cloud container. Budget: `[logger] hotpath_slow_ms = 5`.

| Measure                    | macOS engine (Lua 5.4) | Linux engine (LuaJIT) |
| -------------------------- | ---------------------- | --------------------- |
| Load fr + en (after ready) | 484 ms                 | 239 ms                |
| Memory                     | 25 MB                  | 21 MB                 |
| Correction, median / 95 %  | 0.6 / 1.1 ms           | 1.2 / 3.4 ms          |
| Completion, median / 95 %  | 0.8 / 2.1 ms           | 0.4 / 1.2 ms          |

A correction runs once per word end; the slowest are words with a wrong letter. On
Windows the engine runs in its own process: the key only queues the request.

The engine of the words in context looks for two mistakes in one word in about
2 ms at the 99th percentile in Lua 5.4, 0.7 ms at the median; its figures are in
[Words in context](../../../../packages/features/dictionary/docs/word-context.md).

## Known limits

- Lexique keeps frequent subtitle spellings as words (`ca`): the layer
  leaves them alone; the French autocorrection catalogue owns those.

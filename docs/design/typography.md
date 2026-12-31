<!-- docs/design/typography.md -->

# Typography while typing

You type `L'important, c'est le "détail"... Non ?` and the application receives
« L’important, c’est le « détail »… Non ? », with the no-break spaces French
puts there. It works on any layout and is off by default on Windows, macOS and
Linux. The Ergopti layout already types most of these characters; correct text
is never touched, so the two live together.

## One rule engine, no catalogue entries

A quote opens or closes according to what precedes it, and a colon is
punctuation only once the next key says so. A catalogue entry sees a trigger,
not its context, so the rules are a small engine:

- **Data**: `packages/features/hotstrings/catalog/common/typography.json` holds
  every character, code marker, elision, follower and language profile.
- **Engine**: one function of the typed character and the text before it. It
  answers nothing or one edit: the text it takes away (the typed character
  included) and the text it puts there. macOS and Linux share the Lua engine
  (`packages/features/hotstrings/src/common/dynamic/typography/`), Windows runs a port
  (`packages/features/hotstrings/src/windows/engine/dynamic/typography/typography.ahk`) and so does the browser
  (`packages/features/hotstrings/web/src/web/typography.ts`).
- **Vectors**: `packages/features/hotstrings/tests/common/unit/typography.cases.json`,
  replayed by the three engines (the Lua one under LuaJIT and Lua 5.4).

An edit is an ordinary hotstring result. It goes through each driver's existing
burst, suppression, ledger and Backspace undo, and nothing else is new on the
output path. The layer is asked last: a hotstring, the repeat key and the
dictionary all win, and a character they took is not converted.

A no-break space counts as a letter for the hotstrings. After « and its space the
driver therefore starts a new word, so a hotstring still fires inside the quotes;
the layer keeps the text before it.

## Rules

Spaces follow what the repository already types (Ergopti layout, Studio
glossary): U+00A0 before `:` and inside « », U+202F before `;`, `!` and `?`.
Either one already on screen is accepted and left alone.

| Kind       | Typed                                   | French                             | English | Stays as typed                                                                     |
| ---------- | --------------------------------------- | ---------------------------------- | ------- | ---------------------------------------------------------------------------------- |
| Apostrophe | `'` after a letter                      | `’`                                | `’`     | after a digit (feet), closing a straight `'…'`, after a string prefix (`f'`, `r'`) |
| Apostrophe | `'` at a word start, then a digit       | `’70s`                             | `’70s`  | then a letter, in French (`'abc'` is more often code than an elision)              |
| Apostrophe | `'` at a word start, then a letter      | unchanged                          | `‘`     |                                                                                    |
| Quotes     | `"` after a space or an opener          | `« ` (`“` inside « »)              | `“`     | after `=`, `[`, `{`, `:`, or `(` glued to a name                                   |
| Quotes     | `"` after a word or a sign              | ` »` or `”`                        | `”`     | when nothing is open; after a digit when nothing is open (inches)                  |
| Spaces     | space, then `? ! : ;` or `»`            | the space becomes the no-break one | nothing | see « Taken back »                                                                 |
| Spaces     | `? ! : ;` glued to a word               | the space is added                 | nothing | the word looks like a URL, a path, an address, a drive letter or code              |
| Spaces     | `:` after digits alone, then a space    | the space is added                 | nothing | times, ratios, ports, IPv6                                                         |
| Spaces     | space after `«`                         | not doubled                        | nothing |                                                                                    |
| Ellipsis   | `...`                                   | `…`                                | `…`     | four dots, `../..`, `[...list]`, `1...10`                                          |
| Dashes     | `--` between spaces, or at a line start | `—`, spaces kept                   | `—`     | `--option`, `i--`, `---`                                                           |

The dash is the em dash with ordinary spaces: the interface texts and the French
novels of the corpus write it that way.

### Taken back

`?`, `!`, `:` and `;` convert at once, because a sentence often ends there and
Enter gives no second chance (`La liste:` then Enter). The conversion stays provisional until a space or a line
break confirms it. A letter, a digit or a symbol refutes it, and the text
returns to what was typed: ` :)`, ` :D`, ` :tada:`, `https://`, `std::`, `!=`,
`a ?.b`. Both forms
look alike on screen, so nobody sees the correction. A refutation has no undo of
its own.

### Code

Nothing is converted:

- between `{` and `}`, between backticks, inside a ``` fence;
- on a line that holds a code marker (`==`, `=>`, `~=`, `&&`, `()`, `</`…), that
  starts with `=` (a spreadsheet formula, in any application), or whose straight
  quotes were already kept;
- in a word that holds `/`, `\`, `@`, `_`, `=`, `<`, `&`, `#`… or an inner dot.

## Undo

Backspace right after a conversion gives back what was typed, through the
existing hotstring undo and its delay (`hotstrings.backspace_restore_window_ms`).
The place is then left alone, even if the same character is deleted and typed
again. A straight quote restored this way also keeps its closing one straight.

## Where the layer is silent

- Password fields, paused driver, game mode and `hotstrings.disabled_apps`: the
  layer sits behind the gates hotstrings already have.
- `hotstrings.personal_only_apps`: only the user's own hotstrings run there, and
  these rules ship with the program.
- A field no one could read (macOS and Linux): it may be a password.
- An application whose name is unknown.
- Terminals and code editors: the dictionary's `excluded_apps.json`, reused.
- Remote desktops: a short list in `typography.json`. The insertion policy of
  branch `hotstring-insertion` names the same hosts; once both are on `dev` the
  list becomes a lookup there.
- While a hotstring or a tap-hold output is written: only the user's own
  characters reach the function.
- Dead keys: the engine sees the composed character, never the dead key.

## Languages

`hotstrings.typography.language` is `fr` (default), any other of the 21 interface
languages, or `fr-CA`, the French of Canada. One visible choice was preferred to
following the language packs: the packs are off by default, both can be on, and
switching one on for its abbreviations would change the quotes without a word. A
choice per application can come later.

| Language          | Quotes | Inner quotes | `--` | `'` at a word start |
| ----------------- | ------ | ------------ | ---- | ------------------- |
| Dansk             | “…”    |              | –    |                     |
| Deutsch           | „…“    | ‚…‘          | –    |                     |
| English           | “…”    |              | —    | ‘                   |
| Español           | «…»    | “…”          | —    |                     |
| Français          | «…»    | “…”          | —    |                     |
| Français (Canada) | «…»    | “…”          | —    |                     |
| Italiano          | «…»    | “…”          | —    |                     |
| Nederlands        | “…”    |              | –    | ’                   |
| Norsk             | «…»    |              | –    |                     |
| Polski            | „…”    | «…»          | –    |                     |
| Português         | “…”    |              | —    |                     |
| Svenska           | ”…”    |              | –    | ’                   |
| Türkçe            | “…”    |              | —    | ‘                   |
| Čeština           | „…“    | ‚…‘          | –    |                     |
| Русский           | «…»    | „…“          | —    |                     |
| Українська        | «…»    | „…“          | —    |                     |
| עברית             | ”…”    |              | –    |                     |
| العربية           | «…»    | “…”          | —    |                     |
| हिन्दी            | “…”    |              | —    | ‘                   |
| 中文              | “…”    |              | —    | ‘                   |
| 日本語            | 「…」  | 『…』        | —    |                     |
| 한국어            | “…”    |              | —    | ‘                   |

No inner quotes: the language nests single quotes, which have their own key. Only
French puts spaces inside its quotes and before `? ! : ;`. In Canada it does so inside
its quotes and before `:` alone: `Oui! Non? « Oui » : bien.` A space the user types
before the other signs stays as it was typed. The table above, « Rules »,
describes French and English; the other languages follow the same rules with these
marks.

A written variety such as `fr-CA` has rules of its own but no translation: its name is
one of the `variants` of `locale_names.json`, which only the settings about how the
user writes offer. The space after the magic key reads the same profiles, so a language
that puts a space before a sign is said once, in `typography.json`.

- **Source**: the quotes are those of Unicode CLDR 49 (`cldr-misc-full`,
  `delimiters.json`), with three exceptions. Spanish takes «…» first, as the RAE
  recommends (<https://www.rae.es/dpd/comillas>); CLDR has “…”. Arabic takes «…», which
  a W3C internationalization discussion calls the preferred form and whose glyphs turn
  with the writing direction; CLDR has ”…“. Dutch takes “…”, the double mark of the
  key that is typed; CLDR has ‘…’, and usage is divided. Danish follows CLDR, though
  »…« and „…“ are current in print.
- **Source of the signs in Canada**: the Office québécois de la langue française
  (<https://vitrinelinguistique.oqlf.gouv.qc.ca/22039/la-typographie/espacement/espacement-avant-et-apres-les-signes-de-ponctuation-et-les-symboles>).
  It accepts a thin space before `? ! ;` in careful typography, and writes none otherwise.
- **Not checked against an authority**: the dashes and the leading apostrophes, which
  follow common usage. No native speaker has reviewed the table.
- **A mark that changes side**: “ opens in English and closes in German, Czech, Russian
  and Ukrainian, so what a quote can follow is computed per language. Swedish and Hebrew
  open and close with the same mark: what precedes it decides.
- **Hebrew acronyms** (`צה"ל`): a mark followed by a letter gives back what was typed.
- **Chinese and Japanese**: no space precedes a quotation, so a quote after a wide
  character opens when nothing is open. An input method that composes the text itself
  never sends these keys to the layer.
- **Not done**: `¿` and `¡`, which would need text far behind the caret to change; the
  single quotes typed with `'` in German and Czech, which stay straight; the
  guillemets of Swiss German.

Novels typed the plain way, on 2026-12-22 (quotes, apostrophes and ellipses; the
dashes of these files are not typographic):

| Text                         |       Marks |    Rate |
| ---------------------------- | ----------: | ------: |
| Die Verwandlung (German)     |   264 / 265 | 99.62 % |
| Effi Briest (German)         | 3003 / 3229 | 93.00 % |
| Marianela (Spanish)          |   902 / 916 | 98.47 % |
| Pinocchio (Italian)          | 1479 / 1484 | 99.66 % |
| Ricordi d'infanzia (Italian) | 2797 / 2803 | 99.79 % |

Effi Briest nests its quotations with `'`, which stays straight: 173 of its 226 misses.
Most others come from the files' own markup (`_word_`, `--` glued to a quote). The
other languages have no novel here: their vectors and their example are the only proof.

## Settings

Section `hotstrings.typography`: `active` (default off), `apostrophe`,
`quotes`, `spaces`, `ellipsis`, `dashes` (default on, so the one switch is
enough), and `language`. Tray: Hotstrings › Typography. 21 locales.

The maintainer decided on 2026-12-22: off by default, and offered by the first-run
wizard in one click with an example. The offer is the page `typography` of
`[onboarding]` in the manifest, right after the hotstrings, the same on the three
systems. It starts at No. The rules start from the wizard's language until one is
chosen or configured. The example
comes from `typography.json`, and the three engines' tests type it.

Code typed outside an editor may change (below): the switch and the wizard say so.

## Cost

A key that is not one of the characters above costs one table lookup and one
test for a provisional conversion. The context, at most the engine's 256
characters, is read only for those characters.

Measured on 2026-12-22 on a cloud machine (AutoHotkey under Wine), in microseconds,
with the 256 characters full:

| Key               | Lua 5.4 (macOS) | LuaJIT (Linux) | AutoHotkey | Browser |
| ----------------- | --------------: | -------------: | ---------: | ------: |
| A letter          |            0.08 |        < 0.001 |       0.46 |   0.009 |
| `'` that converts |              60 |             32 |        546 |       9 |
| `"` that converts |              25 |             15 |        256 |       7 |

The hotstring buffer is emptied after three seconds without typing. The layer
keeps the text the pause forgot, so `"` typed after a pause still closes its
quotation; it does the same after a hotstring that ends its word, and after
Enter. Backspace keeps it too when it erases all that was typed since: `l`, a
pause, `a`, Backspace, then `'` gives `l’`. A click, an arrow, a shortcut or a
change of window or field forgets it, whatever the word options say. The hotstrings
themselves never read this text, so none fires across a pause. The three computers
replay `typography_pause.cases.json` for this.

## Proof

1. Idempotence: the typographic texts of the vectors, typed again, never change.
2. Neutrality: the code, URLs, e-mail addresses, times, IPv6 and JSON of the
   vectors never change.
3. French corpus: three novels whose files carry full typography are typed the
   plain way, with and without the habit spaces, and compared with the original.
4. The Lua, JavaScript and AutoHotkey engines give the same answer on the
   vectors and on random text.

### French corpus, measured on 2026-12-22

Marks that come out as printed, typed with the habit spaces:

| Text                 |         Marks |    Rate |
| -------------------- | ------------: | ------: |
| Maria Chapdelaine    |   4609 / 4632 | 99.50 % |
| Poil de Carotte      |   3306 / 3308 | 99.94 % |
| Bubu de Montparnasse |   2740 / 2754 | 99.49 % |
| **The three**        | 10655 / 10694 | 99.64 % |

Without the habit spaces the total is 10654 (99.63 %). The 39 failures, by kind:

- **Quotes, 23**: a quotation the file never closes or closes at the next
  paragraph; the marks after it swap until the paragraph ends.
- **Apostrophes, 13**: straight in the file itself, except one (`r’trouver`, read as a
  string prefix).
- **Signs, 3**: the file lacks the space French wants, and the layer adds it.
- **Ellipses and dashes, 0** out of 1237.

Of the 2905 paragraphs of the files, 8 change when their printed form is typed
again: the same unclosed quotations, straight apostrophes and missing spaces.

### Code typed outside an editor, measured the same day

Editors and terminals are excluded, so this is code typed in a chat or a web
form, without a fence. Lines that change: Lua 92 of 6769 (1.4 %), JavaScript 11 of
2245 (0.5 %), TypeScript 60 of 2606 (2.3 %), JSON none of 20798.

## Known limits

- Prose cannot be told from unbraced code outside an editor: `color: red` typed
  in a chat gets the French space. Backspace undoes it.
- A hotstring that also turns `...` into `…` wins, being asked first.
- A quotation longer than 256 characters still closes, but a quote opened inside
  it beyond that distance is not seen as nested.

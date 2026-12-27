# Mutation lot: web-imports-palette

Hotstring and remap importers, palette. Branch `mutation/web-imports-palette`. Tests: JavaScript. Rules: [README.md](README.md).

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 6,692 mutants of the 6,913 judged in the files a check loads, 3,724 killed (**56 %**), 1,667 survived, 1,301 that no check executes. Files judged almost in full: 95 of 101; in the others the score is that of a sample spread over the file. Files no check loads: 0. Survivors: [web-imports-palette.survivors.tsv](web-imports-palette.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-imports-palette.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-imports-palette.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-imports-palette.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                                     | Mutants | Judged | Score | Survived | Not executed | Checks |
| -------------------------------------------------------- | ------: | -----: | ----: | -------: | -----------: | -----: |
| `remap_import/adapters/kanata.js`                        |     192 |    192 |  59 % |       63 |           15 |     11 |
| `hotstring_import/adapters/alfred.js`                    |     190 |    190 |  57 % |       38 |           44 |     11 |
| `hotstring_import/adapters/breevy.js`                    |     188 |    188 |  63 % |       54 |           16 |     11 |
| `hotstring_palette/page/choice_list.js`                  |     179 |     60 |  85 % |        9 |            0 |      2 |
| `hotstring_import/adapters/textblaze.js`                 |     166 |    166 |  60 % |       48 |           19 |     11 |
| `hotstring_import/adapters/beeftext.js`                  |     158 |    158 |  61 % |       36 |           26 |     11 |
| `remap_import/adapters/karabiner.js`                     |     158 |    158 |  56 % |       59 |           10 |     11 |
| `hotstring_import/adapters/raycast.js`                   |     154 |    154 |  68 % |       34 |           16 |     11 |
| `remap_import/adapters/qmk.js`                           |     138 |    138 |  64 % |       50 |            0 |     11 |
| `hotstring_import/adapters/rockettypist.js`              |     136 |    136 |  59 % |       41 |           15 |     11 |
| `hotstring_import/readers/date_dialects.js`              |     135 |    135 |  59 % |       55 |            0 |     11 |
| `hotstring_import/readers/rtf.js`                        |     128 |    128 |   0 % |        8 |          120 |     11 |
| `remap_import/adapters/keyd.js`                          |     126 |    126 |  70 % |       37 |            1 |     11 |
| `remap_import/adapters/powertoys.js`                     |     126 |    126 |  49 % |       59 |            5 |     11 |
| `hotstring_import/adapters/parts/autohotkey_script.js`   |     120 |    120 |  80 % |       14 |           10 |     11 |
| `hotstring_import/adapters/parts/autohotkey_send.js`     |     120 |    120 |  43 % |       62 |            6 |     11 |
| `hotstring_palette/page/shell.js`                        |     115 |     60 |  48 % |       18 |           13 |      1 |
| `hotstring_import/adapters/circut.js`                    |     109 |    109 |  64 % |       24 |           15 |     11 |
| `hotstring_import/readers/dates.js`                      |     108 |    108 |  44 % |       40 |           21 |     11 |
| `hotstring_import/adapters/textexpander.js`              |     107 |    107 |  82 % |       14 |            5 |     11 |
| `hotstring_import/core/output_text.js`                   |     105 |    105 |  74 % |       23 |            4 |     11 |
| `hotstring_import/wizard/rows.js`                        |     103 |    103 |   0 % |        8 |           95 |      7 |
| `hotstring_import/adapters/autokey.js`                   |      97 |     97 |  84 % |       12 |            4 |     11 |
| `remap_import/adapters/xremap.js`                        |      96 |     96 |  56 % |       38 |            4 |     11 |
| `remap_import/adapters/zmk.js`                           |      92 |     92 |  54 % |       42 |            0 |     11 |
| `hotstring_import/readers/delimited.js`                  |      91 |     91 |  90 % |        6 |            3 |     11 |
| `hotstring_import/adapters/parts/textexpander_macros.js` |      91 |     91 |  63 % |       27 |            7 |     11 |
| `hotstring_import/plan/toml.js`                          |      86 |     86 |  52 % |       17 |           24 |     11 |
| `hotstring_import/plan/apply.js`                         |      84 |     84 |  75 % |       18 |            3 |     11 |
| `hotstring_import/adapters/parts/espanso_variables.js`   |      81 |     81 |  58 % |       21 |           13 |     11 |
| `hotstring_palette/search/match.js`                      |      80 |     60 |  47 % |       25 |            7 |      1 |
| `hotstring_import/adapters/parts/espanso_match.js`       |      78 |     78 |  69 % |       14 |           10 |     11 |
| `hotstring_palette/page/create.js`                       |      73 |     60 |  57 % |       25 |            1 |      1 |
| `hotstring_import/adapters/phraseexpress.js`             |      71 |     71 |  42 % |       30 |           11 |     11 |
| `hotstring_import/adapters/typinator.js`                 |      71 |     71 |  63 % |       21 |            5 |     11 |
| `hotstring_palette/page/movement.js`                     |      69 |     60 |  77 % |       13 |            1 |      1 |
| `remap_import/adapters/autohotkey_remaps.js`             |      69 |     69 |  49 % |       35 |            0 |     11 |
| `hotstring_import/readers/bytes.js`                      |      68 |     68 |  26 % |       33 |           17 |     11 |
| `hotstring_import/adapters/csv.js`                       |      65 |     65 |  42 % |       38 |            0 |     11 |
| `hotstring_palette/page/rows.js`                         |      65 |     60 |  37 % |       35 |            3 |      1 |
| `hotstring_import/wizard/reading.js`                     |      64 |     64 |   0 % |        2 |           62 |      7 |
| `hotstring_import/core/collector.js`                     |      62 |     62 |  76 % |        8 |            7 |     11 |
| `hotstring_import/readers/plist.js`                      |      60 |     60 |  83 % |        7 |            3 |     11 |
| `hotstring_import/adapters/espanso.js`                   |      60 |     60 |  68 % |       16 |            3 |     11 |
| `hotstring_import/adapters/autocorrect.js`               |      59 |     59 |  88 % |        6 |            1 |     11 |
| `hotstring_palette/page/digits.js`                       |      59 |     59 |  37 % |       20 |           17 |      1 |
| `hotstring_import/plan/plan.js`                          |      58 |     58 |  81 % |       10 |            1 |     11 |
| `hotstring_import/readers/plist_scanner.js`              |      58 |     58 |  69 % |       11 |            7 |     11 |
| `hotstring_import/wizard/found.js`                       |      57 |     57 |   0 % |        2 |           55 |      7 |
| `hotstring_import/plan/revert.js`                        |      56 |     56 |  77 % |        9 |            4 |     11 |
| `hotstring_import/core/output.js`                        |      56 |     56 |  86 % |        7 |            1 |     11 |
| `hotstring_import/wizard/dialog.js`                      |      56 |     56 |   0 % |        2 |           54 |      7 |
| `hotstring_import/plan/advise_texts.js`                  |      55 |     55 |  91 % |        5 |            0 |     11 |
| `hotstring_palette/page/navigation.js`                   |      55 |     55 |  60 % |       21 |            1 |      1 |
| `hotstring_import/wizard/remaps.js`                      |      53 |     53 |   0 % |        5 |           48 |      7 |
| `hotstring_import/wizard/ways_in.js`                     |      53 |     53 |   0 % |        2 |           51 |      7 |
| `hotstring_import/readers/spreadsheet.js`                |      52 |     52 |  62 % |       10 |           10 |     11 |
| `hotstring_import/wizard/group_parts.js`                 |      52 |     52 |   0 % |        2 |           50 |      7 |
| `remap_import/core/judge.js`                             |      51 |     51 |  86 % |        4 |            3 |     11 |
| `hotstring_palette/page/host.js`                         |      50 |     50 |  48 % |       13 |           13 |      1 |
| `hotstring_import/plan/import_model.js`                  |      48 |     48 |  88 % |        6 |            0 |     11 |
| `hotstring_import/core/dependencies.js`                  |      48 |     48 |  58 % |       19 |            1 |     11 |
| `hotstring_palette/page/actions_menu.js`                 |      48 |     48 |  38 % |       18 |           12 |      1 |
| `remap_import/core/parsing.js`                           |      48 |     48 |  71 % |        8 |            6 |     11 |
| `hotstring_import/wizard/preview.js`                     |      47 |     47 |   0 % |        2 |           45 |      7 |
| `hotstring_import/adapters/own_export.js`                |      46 |     46 |  87 % |        5 |            1 |     11 |
| `hotstring_import/adapters/autohotkey.js`                |      42 |     42 |  76 % |       10 |            0 |     11 |
| `hotstring_import/core/vocabulary.js`                    |      42 |     42 |  81 % |        8 |            0 |     11 |
| `hotstring_import/plan/advise_triggers.js`               |      42 |     42 |  81 % |        8 |            0 |     11 |
| `hotstring_palette/search/commands.js`                   |      42 |     42 |  64 % |       14 |            1 |      1 |
| `hotstring_import/readers/table.js`                      |      41 |     41 |  88 % |        4 |            1 |     11 |
| `hotstring_import/adapters/macos_text_replacements.js`   |      41 |     41 |  73 % |        7 |            4 |     11 |
| `remap_import/core/vocabulary.js`                        |      41 |     41 |  39 % |       25 |            0 |     11 |
| `hotstring_import/readers/table_row.js`                  |      40 |     40 |  65 % |       12 |            2 |     11 |
| `hotstring_import/core/translate.js`                     |      40 |     40 |  85 % |        4 |            2 |     11 |
| `hotstring_import/wizard/advice_actions.js`              |      39 |     39 |   0 % |        2 |           37 |      7 |
| `hotstring_palette/page/actions.js`                      |      38 |     38 |  50 % |       19 |            0 |      1 |
| `hotstring_import/core/diagnose.js`                      |      37 |     37 |  43 % |       10 |           11 |     11 |
| `hotstring_import/core/registry.js`                      |      37 |     37 |  59 % |       10 |            5 |     11 |
| `hotstring_import/core/structure.js`                     |      35 |     35 |  66 % |        4 |            8 |     11 |
| `remap_import/core/report.js`                            |      34 |     34 |  94 % |        2 |            0 |     11 |
| `hotstring_import/wizard/advice.js`                      |      33 |     33 |   0 % |        3 |           30 |      7 |
| `hotstring_import/wizard/table.js`                       |      33 |     33 |   0 % |        2 |           31 |      7 |
| `remap_import/core/sexp.js`                              |      33 |     33 |  85 % |        5 |            0 |     11 |
| `hotstring_import/wizard/planning.js`                    |      32 |     32 |   0 % |        2 |           30 |      7 |
| `hotstring_palette/page/state.js`                        |      32 |     32 |  69 % |       10 |            0 |      1 |
| `hotstring_import/core/parsing.js`                       |      31 |     31 |  74 % |        5 |            3 |     11 |
| `hotstring_palette/search/query.js`                      |      31 |     31 |  77 % |        7 |            0 |      1 |
| `hotstring_import/plan/advise_losses.js`                 |      29 |     29 |  66 % |        5 |            5 |     11 |
| `hotstring_import/readers/entities.js`                   |      28 |     28 |  39 % |        7 |           10 |     11 |
| `hotstring_import/wizard/finish.js`                      |      28 |     28 |   0 % |        2 |           26 |      7 |
| `hotstring_import/wizard/entries.js`                     |      26 |     26 |   0 % |        2 |           24 |      7 |
| `hotstring_import/wizard/group.js`                       |      22 |     22 |   0 % |        2 |           20 |      7 |
| `hotstring_import/wizard/sources.js`                     |      20 |     20 |   0 % |        2 |           18 |      7 |
| `hotstring_import/core/advisor.js`                       |      19 |     19 |  58 % |        6 |            2 |     11 |
| `hotstring_import/adapters/atext.js`                     |      10 |     10 |  80 % |        2 |            0 |     11 |
| `hotstring_import/wizard.js`                             |       7 |      7 |   0 % |        1 |            6 |      7 |
| `hotstring_palette/script.js`                            |       3 |      3 |  67 % |        1 |            0 |      2 |
| `hotstring_import/advice.js`                             |       2 |      2 | 100 % |        0 |            0 |     11 |
| `hotstring_import/core.js`                               |       2 |      2 | 100 % |        0 |            0 |     11 |
| `remap_import/core.js`                                   |       2 |      2 | 100 % |        0 |            0 |     11 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `hotstring_import/plan/*`, `hotstring_import/core/*`, `remap_import/core/*`.
New tests: `test-mutation-import-plan-*.cjs`.
Imitate: test-hotstring-import.cjs, test-hotstring-import-choices.cjs.

- Applying a plan changes exactly the chosen entries; reverting puts the library back byte for byte.
- A trigger already present is kept, replaced or renamed as chosen; nothing is dropped silently: each loss is reported.
- The TOML written reads back the same (quotes, backslashes, newlines, non-ASCII keys).
- Format detection and dependencies; a malformed file gives a diagnosis, never a partial import.

#### Agent B

Sources: `hotstring_import/readers/*`.
New tests: `test-mutation-import-readers-*.cjs`.
Imitate: test-lib-hotstring-import.cjs.

- CSV/TSV: quotes, doubled quotes, newline in a cell, separator guess, header row.
- Byte decoding: UTF-8 with BOM, UTF-16 both orders, Windows-1252.
- RTF to text, XML and binary plist, entities, spreadsheets; truncated input is refused.
- Date formats of other tools translated to the template language, unknown ones reported.

#### Agent C

Sources: `hotstring_import/adapters/{alfred,breevy,textblaze,beeftext,raycast,rockettypist,circut,textexpander}.js`, `hotstring_import/adapters/parts/textexpander_macros.js`.
New tests: `test-mutation-import-adapters-a-*.cjs`.
Imitate: test-hotstring-import.cjs.

- One export file per tool: every field becomes trigger, replacement and options.
- Each macro of the tool is translated or reported as lost; disabled and empty entries are reported.

#### Agent D

Sources: `hotstring_import/adapters/{autohotkey,autokey,espanso,phraseexpress,typinator,csv,autocorrect,own_export,macos_text_replacements,atext}.js`, `hotstring_import/adapters/parts/{autohotkey_*,espanso_*}.js`.
New tests: `test-mutation-import-adapters-b-*.cjs`.
Imitate: test-hotstring-import-command-line.cjs.

- AutoHotkey hotstring options and Send syntax; espanso variables and matches.
- Own export reads back exactly; each unsupported construct is reported, never executed.

#### Agent E

Sources: `remap_import/adapters/*`, `hotstring_import/wizard*`, `hotstring_import/advice.js`, `hotstring_import/core.js`.
New tests: `test-mutation-import-wizard-*.cjs`.
Imitate: test-hotstring-import-choices.cjs.

- Kanata, Karabiner, QMK, keyd, PowerToys, xremap, ZMK and AHK remaps: supported ones kept, others reported with a reason.
- Wizard: choose a way in, read, preview rows, take advice, finish; back and cancel write nothing.

#### Agent F

Sources: `hotstring_palette/*`.
New tests: `test-mutation-palette-*.cjs`.
Imitate: test-hotstring-palette-page.cjs, test-hotstring-choice-page.cjs.

- Fuzzy match and ranking of triggers and texts, accents folded; command queries.
- Arrow, page and digit keys choose; Enter inserts the chosen one; Escape closes; the actions menu.
- Creating a hotstring from the palette; the choice list of an entry with several results.

## State on 27 December, 02:30 (Paris time)

Branch `mutation/web-imports-palette-tests`.

**Measured** from nothing with `web-lots.measure.cjs`: 7,070 mutants judged, 217 survivors, no unexecuted line, **96.9 % killed**. Every survivor is listed below with the reason no test can see it: the lot's score without them is 100 %. The table above is the one from before these tests.

**To resume** (nothing is left to write): take `web-lots.measure.cjs`, `web-lots.trace.cjs` and `web-imports-palette.web.json` from `origin/mutation/measure-web` (`git restore --overlay --source=origin/mutation/measure-web tools/mutation/modules`, never committed), then run the commands above.

**Bugs fixed** (shared page code, so Windows, macOS and Linux; each has a test seen red first): hidden palette result still selectable behind the pause row; AutoHotkey `:SP:` flagged; Espanso fractional date offset aborting the import; macro named like an object property aborting the import; CDATA decoded in property lists; RTF flattening (no caller yet); date padding modifiers and ICU apostrophes; `%c`, `%x`, `%X` and dates without a format skipped; unbounded key paths and user-chosen names (keys, elements, extension) in the unrecognized file report; commented QMK combos reported; removing an import source moving « Do not import » to another row.

**Found, not fixed.**

- ICU and Moment `d`, `M`, `H` are padded and `h:mm a` loses the 12-hour clock, although the app has `D`, `M`, `H`, `h`, `A` tokens.
- An unterminated CSV quote puts the rest of the file in one cell without a warning; `[` and `]` in literal date text are dropped without a report.
- The Breevy reader cuts a tag at a literal `>` inside an attribute.
- Two sources with the same common-word trigger give two identical advice lines; an opened « Not imported » list can move to the next source after a removal.

### Equivalent mutants

#### Palette, plan, readers and wizard

- `hotstring_import/plan/advise_texts.js` line 33: `'existing'` => `''`: `from` is only ever compared with 'import'.
- `hotstring_import/plan/advise_triggers.js` line 21: `<` => `<=`: the only extra prefixes are whole words, and a trigger equal to a word is answered as a common word before the prefixes are read.
- `hotstring_import/plan/advise_triggers.js` line 30: `''` => `'mutated'`: a trigger with a non-letter differs from its cleaned form either way, and the cleaned form is only used when equal.
- `hotstring_import/plan/apply.js` line 15: `-1` => `-2` and `1` => `2`: a sort only reads the sign of its comparator.
- `hotstring_import/plan/apply.js` line 77: `categories: 0` => `categories: 1`: overwritten by the number of created categories before anything reads it.
- `hotstring_import/plan/revert.js` line 23: `-1` => `-2`: the value is only tested with `< 0`.
- `hotstring_import/readers/bytes.js` line 29: `>= 3` => `> 3` or `>= 4`: only a file of the three mark bytes alone differs, and TextDecoder drops the mark itself, so the text is empty either way.
- `hotstring_import/readers/dates.js` line 82: `literal` => `true`: for an empty literal the branch appends the empty string.
- `hotstring_import/readers/plist_scanner.js` line 55: `end < 0` => `end <= 0` or `end < 1`: the closing tag is only searched after an opening tag, so it is never found at index 0.
- `hotstring_import/readers/rtf.js` line 37: key `'\n'` => `''`: a symbol missing from the table is written as itself, which is the same line feed.
- `hotstring_import/readers/rtf.js` line 53: `fallback: false` => `true`: what the ignorable-destination mark skips is inside the group it silences, and a skipped fallback is never a brace.
- `hotstring_import/readers/rtf.js` line 60: `+ 65536` => `- 65536`: String.fromCharCode wraps modulo 65536.
- `hotstring_import/readers/spreadsheet.js` line 27: `columns: 0` => `columns: 1`: the starting columns are only compared when a share equals 0, and every counted share is above 0.
- `hotstring_import/readers/spreadsheet.js` line 33: `+ 1` => `+ 2`: every share doubles alike and only shares are compared.
- `hotstring_import/readers/table_row.js` line 23: `columns[field] === undefined` => `false`: cells are an array, so reading the index undefined already gives undefined.
- `hotstring_import/wizard/advice.js` lines 31-33: `''` => `'mutated'`: each value is only printed by texts and actions of advice codes that always set it.
- `hotstring_import/wizard/entries.js` line 41: `<` => `<=`, `-1` => `-2`, `1` => `2`: a folder never holds two entries of one name, and a sort only reads the sign.
- `hotstring_import/wizard/finish.js` line 19: `!state.planned` => `false`: the import button is disabled whenever no plan is held, and a disabled button fires no click.
- `hotstring_import/wizard/planning.js` line 20: `format` => `true`: parse() with an undefined format detects it, as parse() without one does.
- `hotstring_palette/page/actions.js` line 31: `!entry` => `false`: the actions only open with a result listed, and the active index is kept in range by every draw.
- `hotstring_palette/page/choice_list.js` line 35: `-1` => `-2` or `undefined`: the row of a digit is only used when `>= 0`.
- `hotstring_palette/page/choice_list.js` line 36: `''` => `'mutated'`: neither matches the digit key pattern.
- `hotstring_palette/page/choice_list.js` line 37: `-1` => `-2`: the row of a digit is only used when `>= 0`.
- `hotstring_palette/page/digits.js` line 29: `''` => `'mutated'`: neither matches the digit key pattern.
- `hotstring_palette/page/digits.js` line 32: `key >= 0` => `true`, `-1` => `-2`: indexOf already answers -1, and any negative index means no digit.
- `hotstring_palette/page/movement.js` line 44: `step < 0` => `step <= 0` or `step < 1`: a step is only -1 or 1.
- `hotstring_palette/page/movement.js` line 46: `step > 0` => `step >= 0`: a step is only -1 or 1.
- `hotstring_palette/page/navigation.js` line 33: `count - 1` => `count + 1`: the draw that follows brings the index back to the last result, or to 0 without results.
- `hotstring_palette/page/shell.js` line 49: `-1` => `-2`: the index is only tested with `< 0` and `>= 0`.
- `hotstring_palette/page/state.js` line 20: `active: 0` => `1`: the draw at load, without results, brings it back to 0 before anything reads it.
- `hotstring_palette/page/state.js` line 25: `panelActive: 0` => `1`: set to 0 each time the actions open, and only read while they are open.
- `hotstring_palette/script.js` line 34: `render()` => `void 0`: before the host answers, the page already shows what that draw writes: hidden pills, empty list and status.
- `hotstring_palette/search/commands.js` line 26: `''` => `'mutated'`: neither text has a word starting with #, so both offer nothing.
- `hotstring_palette/search/commands.js` line 27: all five mutants of the empty or trailing blank guard: without it the last word is empty or has no #, and the answer is null all the same.
- `hotstring_palette/search/match.js` line 46: `false` => `true`: with several words every kept entry gets one tier either way, so the order is unchanged.
- `hotstring_palette/search/match.js` lines 73 and 74: `1` => `2`: only the order of the two tiers counts.

#### Import adapters and core

- `adapters/alfred.js` line 47: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback, no input can tell.
- `adapters/alfred.js` line 56: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/alfred.js` line 81: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/alfred.js` line 70: `true` => `false`: the raw flag only skips escaping, and a shift holds digits, signs and unit letters, none of them escaped.
- `adapters/alfred.js` line 162: `collection` => `true`: the collector drops empty category names, so [''] files like [].
- `adapters/atext.js` line 25: `return 0` => `return undefined`: detect() is only read through `score > 0`.
- `adapters/beeftext.js` line 50: `args.length` => `true`: args[-1] is undefined, which every later test treats as the empty format.
- `adapters/beeftext.js` line 51: `''` => `'mutated'`: the replacement text holds no shift, so the offsets stay empty.
- `adapters/beeftext.js` line 67: `''` => `'mutated'`: neither name is a key of the table.
- `adapters/beeftext.js` line 68: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/beeftext.js` line 73: `true` => `false`: the wait argument is a number and "ms", nothing to escape.
- `adapters/beeftext.js` line 84: `rest` => `true`: the group is always a string; [''] and [] read the same for every handler.
- `adapters/beeftext.js` line 116: `groups.get(combo.group)` => `true`: the collector drops the undefined category name.
- `adapters/breevy.js` line 66: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/breevy.js` line 84: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/breevy.js` line 82: `true` => `false`: the date parts of the table hold no escaped character.
- `adapters/breevy.js` line 101: `/&#10;/g` => `/(?!)/`: htmlToText decodes &#10; to the same newline; an attribute holds no '>', so no tag rule sees the difference.
- `adapters/breevy.js` line 139: `' '` => `''`: the attributes follow a word boundary, so a name is never their first character.
- `adapters/circut.js` line 40: `true` => `false`: the shift holds nothing to escape.
- `adapters/circut.js` line 47: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/circut.js` line 55: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/circut.js` line 49: `''` => `'mutated'`: neither is a MIN-MAX range.
- `adapters/circut.js` line 50: `true` => `false`: digits and a hyphen are not escaped.
- `adapters/circut.js` line 62: `0` => `1`: the match is `{{` or `}}`, both characters alike.
- `adapters/csv.js` line 26: `return 0` => `return undefined`: detect() is only read through `score > 0`.
- `adapters/csv.js` line 28: `return 0` => `return undefined`: same.
- `adapters/espanso.js` line 55: `!yaml.length` => `false`: `some` over no file is false, which scores 0 too.
- `adapters/espanso.js` line 55: `return 0` => `return undefined`: detect() is only read through `score > 0`.
- `adapters/parts/autohotkey_script.js` line 33: `'S'` => `''`: neither letter is a switch, C, an ignored option or B.
- `adapters/parts/autohotkey_script.js` line 51: `<` => `<=`: the extra pass pushes undefined only in a block never closed, whose text and end position are not used.
- `adapters/parts/autohotkey_script.js` line 65: `<` => `<=`: the extra undefined line matches no pattern and yields nothing.
- `adapters/parts/autohotkey_send.js` line 67: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/parts/autohotkey_send.js` line 84: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/parts/autohotkey_send.js` line 76: `2` => `3`: the modifiers and the pressed key are captured together or not at all.
- `adapters/parts/autohotkey_send.js` line 83: `repeated[2]` => `true`: Number(undefined) is NaN, and builder.key counts NaN as 1.
- `adapters/parts/espanso_variables.js` line 24: `<` => `<=`: offsetOf is never called with 0.
- `adapters/parts/espanso_variables.js` line 24: `0` => `1`: the seconds are a non-zero integer, so `< 1` is `< 0`.
- `adapters/parts/espanso_variables.js` line 34: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/parts/espanso_variables.js` line 42: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/parts/textexpander_macros.js` line 60: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/parts/textexpander_macros.js` line 64: `dates !== undefined` => `true`: every other alternative of the pattern is handled above it.
- `adapters/parts/textexpander_macros.js` line 67: `''` => `'mutated'`: the replacement text holds no adjustment.
- `adapters/phraseexpress.js` line 57: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/raycast.js` line 44: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/raycast.js` line 47: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/raycast.js` line 82: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/raycast.js` line 43: `''` => `'mutated'`: neither is an offset.
- `adapters/raycast.js` line 50: `true` => `false`: the offset holds nothing to escape.
- `adapters/raycast.js` line 92: `return 0` => `return undefined`: detect() is only read through `score > 0`.
- `adapters/raycast.js` line 95: `return 0` => `return undefined`: same.
- `adapters/raycast.js` line 103: `return 0` => `return undefined`: same.
- `adapters/raycast.js` line 95: `!Array.isArray(rows) || !rows.length` => `false`: a parsed JSON value that is no list throws at `.filter` and scores 0; an empty list gives 0/0, which scores 0.
- `adapters/raycast.js` line 95: `||` => `&&`: same two paths, both score 0.
- `adapters/rockettypist.js` line 46: `>` => `>=`: reached only with a non-zero amount.
- `adapters/rockettypist.js` line 47: `true` => `false`: the shift holds nothing to escape.
- `adapters/rockettypist.js` line 53: `''` => `'mutated'`: neither is a key of the table.
- `adapters/rockettypist.js` line 69: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/rockettypist.js` line 71: `''` => `'mutated'`: it only adds an argument no handler reads.
- `adapters/rockettypist.js` line 123: `document.title` => `true`: the collector drops the undefined category name.
- `adapters/textblaze.js` line 45: `''` => `'mutated'`: neither is a shift.
- `adapters/textblaze.js` line 46: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/textblaze.js` line 69: `return ctx.SKIP.UNSUPPORTED_VARIABLE` => `return undefined`: skip code fallback.
- `adapters/textblaze.js` line 113: `Array.isArray(value)` => `false`: the object walk visits the same children of a JSON list in the same order.
- `adapters/textblaze.js` line 129: `folder` => `true`: the collector drops the empty category name.
- `adapters/textblaze.js` line 136: `child && typeof child === 'object'` => `true`: visit() returns at once on anything that is no object.
- `adapters/textblaze.js` line 136: `&&` => `||`: same.
- `adapters/typinator.js` line 59: `true` => `false`: the date tokens hold no escaped character.
- `core/output.js` line 42: `'key'` => `''`: a piece that is neither variable nor text is written as a key.
- `core/output.js` line 73: `return builder` => `return undefined`: no reader chains or reads the result of lookalike().
- `core/output_text.js` line 39: `!templateEngine` => `true`: the engine is only built again, with the same registry and results.
- `core/output_text.js` line 88: `||` => `&&`: only the reason of a refusal of several results is read (collector), never its name.
- `core/output_text.js` line 117: `===` => `!==`: both sides of the comparison are inverted alike.
- `core/parsing.js` line 24: `0` => `1`: the value is overwritten by detect() or by the catch.

#### Remap import

- `remap_import/adapters/autohotkey_remaps.js` line 30: `'escape'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 31: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 41: `'space'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 43: `'backspace'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 42: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 45: `'delete'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 48: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 49: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 50: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 51: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 52: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 53: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/autohotkey_remaps.js` line 65: `/^\s*:[^:]*:/.test(line)` => `false`: the early return only skips hotstring lines, which start with a colon; the hotkey pattern on the next line cannot match such a line, so it is skipped either way
- `remap_import/adapters/autohotkey_remaps.js` line 65: `/^\s*:[^:]*:/` => `/(?!)/`: the early return only skips hotstring lines, which start with a colon; the hotkey pattern on the next line cannot match such a line, so it is skipped either way
- `remap_import/adapters/kanata.js` line 18: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 31: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 36: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 37: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 38: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 40: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 42: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 41: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/kanata.js` line 73: `typeof value === 'string'` => `true`: tapOf is only called with a string: both call sites test `typeof` first, so the other branch is never taken
- `remap_import/adapters/karabiner.js` line 20: `'left_shift'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 17: `'escape'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 18: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 19: `'caps_lock'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 21: `'right_shift'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 32: `'fn'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 38: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 39: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 40: `'page_up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/karabiner.js` line 41: `'page_down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 19: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 18: `'escape'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 29: `'space'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 30: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 32: `'delete'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 31: `'backspace'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 34: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 35: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 37: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 36: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 38: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/keyd.js` line 39: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 19: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 18: `'escape'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 21: `'caps_lock'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 23: `'space'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 25: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 27: `'backspace'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 29: `'delete'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 39: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 40: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 41: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 43: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 44: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/qmk.js` line 87: `cell.trim()` => `true`: only adds an empty cell after the last one (trailing comma or empty LAYOUT); an empty keycode matches no remap and shifts no position
- `remap_import/adapters/qmk.js` line 45: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 16: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 37: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 38: `'backspace'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 36: `'space'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 39: `'delete'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 41: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 40: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 42: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 43: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 44: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/xremap.js` line 45: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 19: `'tab'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 18: `'escape'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 22: `'space'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 26: `'enter'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 28: `'backspace'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 30: `'delete'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 39: `'up'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 40: `'down'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 41: `'left'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 42: `'right'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 43: `'home'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/adapters/zmk.js` line 44: `'end'` => `''`: identity entry of a key table only read as `TABLE[name] || name` (the name lowercased in the QMK and ZMK readers): '' is falsy, so the fallback gives the same name
- `remap_import/core/vocabulary.js` line 47: `'escape'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 48: `'enter'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 49: `'tab'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 50: `'backspace'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 51: `'delete'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 52: `'space'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 53: `'caps_lock'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 54: `'home'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 55: `'end'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 56: `'page_up'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined
- `remap_import/core/vocabulary.js` line 57: `'page_down'` => `''`: identity entry (name = action id): with '' the action lookup is skipped and `catalog.actions.has(item.tap) ? item.tap` returns the same string, or the same undefined

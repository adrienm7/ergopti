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

### Suspected bugs

None established by the measure; it only runs the existing checks.

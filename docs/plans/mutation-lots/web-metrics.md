# Mutation lot: web-metrics

Pages of the typing and application statistics. Branch `mutation/web-metrics`. Tests: JavaScript. Rules: [README.md](README.md).

## Work to do

Measured on 2026-12-26 at 15:52 (Paris time): 526 mutants of the 12,140 judged in the files a check loads, 176 killed (**33 %**), 324 survived, 26 that no check executes. Files judged almost in full: 4 of 24; in the others the score is that of a sample spread over the file. Files no check loads: 0. Survivors: [web-metrics.survivors.tsv](web-metrics.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

### Command of the writers

Once per checkout, as a normal user, with Node, `lua` 5.4 and, for the keyboard DLL, `makensis` on `PATH` (`--overlay` keeps the two scripts of this branch):

```sh
npm ci
git fetch origin mutation/layouts-windows && git restore --overlay --source=fd41cb60dc tools/mutation
export XDG_RUNTIME_DIR=$(mktemp -d)
```

Then, for the source file being worked on (any part of its path):

```sh
node tools/mutation/modules/web-lots.measure.cjs web-metrics.web.json --file=<part of the path>
node tools/mutation/modules/web-lots.measure.cjs web-metrics.web.json --file=<the same> --report --tsv=.mutation-cache
```

The first command traces which checks execute the file (a few minutes, kept in `.mutation-cache/web/`), then judges every mutant; a new test file is traced by the next run. After **editing** an existing check, add `--retrace`. `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-metrics.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test may be a new `tools/test/test-*.cjs` or `tools/test/**/*.test.js`: it must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                     | Mutants | Judged | Score | Survived | Not executed | Checks |
| ---------------------------------------- | ------: | -----: | ----: | -------: | -----------: | -----: |
| `metrics_typing/data.js`                 |    4270 |     12 |   0 % |       12 |            0 |     19 |
| `metrics_typing/table.js`                |    2496 |     12 |   8 % |       11 |            0 |      7 |
| `metrics_apps/state.js`                  |     940 |     12 |  33 % |        8 |            0 |      6 |
| `metrics_typing/state.js`                |     899 |     12 |  17 % |       10 |            0 |     11 |
| `metrics_apps/cards.js`                  |     609 |     12 |   8 % |       11 |            0 |      4 |
| `metrics_typing/heatmap_win.js`          |     356 |     12 |  67 % |        4 |            0 |     12 |
| `metrics_apps/main.js`                   |     290 |     12 |  25 % |        5 |            4 |      4 |
| `metrics_typing/format.js`               |     274 |     12 |  17 % |       10 |            0 |     10 |
| `metrics_apps/modal.js`                  |     230 |     12 |   0 % |        0 |           12 |      3 |
| `metrics_typing/hotstring_habit.js`      |     225 |     12 |  58 % |        5 |            0 |     10 |
| `metrics_typing/find_bar.js`             |     204 |     12 |   0 % |       12 |            0 |      7 |
| `metrics_typing/main.js`                 |     186 |     12 |   8 % |       11 |            0 |      6 |
| `metrics_apps/helpers.js`                |     180 |     12 |  58 % |        5 |            0 |      6 |
| `metrics_typing/modal.js`                |     170 |     12 |  25 % |        9 |            0 |     10 |
| `metrics_typing/time_axis.js`            |     168 |     12 |   0 % |       12 |            0 |      5 |
| `metrics_typing/filters.js`              |     154 |    154 |  29 % |      110 |            0 |     12 |
| `metrics_typing/maintenance.js`          |     108 |    108 |  64 % |       39 |            0 |      7 |
| `metrics_typing/hotstring_usage.js`      |     105 |     12 |  58 % |        5 |            0 |      6 |
| `metrics_answer_parts.js`                |      98 |     12 |   0 % |        2 |           10 |      6 |
| `metrics_numbers.js`                     |      59 |     12 |  58 % |        5 |            0 |     11 |
| `metrics_typing/table_rows.js`           |      52 |     12 |   8 % |       11 |            0 |      6 |
| `metrics_typing/key_tokens.js`           |      43 |     12 |  75 % |        3 |            0 |     10 |
| `metrics_typing/answers/answer_parts.js` |      12 |     12 |   0 % |       12 |            0 |      5 |
| `metrics_typing/answers/finger_names.js` |      12 |     12 |   0 % |       12 |            0 |      6 |

Paths are below `apps/ergoptia/src/_shared/ui/` unless they start with another folder.

### Tasks for up to six agents

Each agent owns its source files and its new test files (in `tools/test/` unless said otherwise), 500 lines a file at most. Order the work inside a task from what the user types or could lose.

#### Agent A

Sources: `metrics_typing/data.js`.
New tests: `test-mutation-metrics-data-*.cjs`.
Imitate: test-typing-metrics-publication-ordering.cjs, test-typing-metrics-partial-live.cjs.

- A published manifest and each live update add up to the same speed, key and app figures as a full reload.
- Speed leaves pauses out; the speed card changes only when the figures are recomputed, not when a tab is drawn.
- Application, date and source filters restrict every table and card; an empty selection shows the empty state.
- The repetition, SFB and heatmap cards: counts, percentages, sort by each column, same-key toggle, zero data.
- An older range answer never replaces a newer one (request id, watchdog); malformed or prototype-named app keys.

#### Agent B

Sources: `metrics_typing/table.js`, `metrics_typing/table_rows.js`.
New tests: `test-mutation-metrics-table-*.cjs`.
Imitate: test-metrics-heatmap-translation.cjs, test-heat-key-label-contrast.cjs.

- Each tab lists its rows; arrow, Home and End keys move between tabs.
- Search narrows the rows by the text typed; sort by each column in both directions; control characters are left out.
- Rows come a batch at a time, « Show more » adds the next batch and removes none.
- Heatmap: color and ink of a key follow its count; tooltip text; function row toggle; Windows labels.

#### Agent C

Sources: `metrics_typing/state.js`, `metrics_typing/filters.js`, `metrics_typing/maintenance.js`, `metrics_typing/modal.js`.
New tests: `test-mutation-metrics-controls-*.cjs`.
Imitate: test-metrics-maintenance.cjs, test-metrics-hotstrings.cjs.

- Default and quick periods give the right first and last day; reset puts every filter back.
- The + Hotstrings and + AI toggles give the matching source flags and tables.
- Export and Purge do nothing before the confirmation, send one request, ignore an answer of another id, and free the buttons on failure. Purge loses user data: test each refusal.
- The application window: search, select all, none, one; the button label; a stored state that is broken.

#### Agent D

Sources: `metrics_apps/state.js`, `metrics_apps/main.js`, `metrics_apps/helpers.js`, `metrics_apps/modal.js`.
New tests: `test-mutation-screen-time-state-*.cjs`.
Imitate: test-metrics-apps-publication-order.cjs, test-metrics-apps-linux-poll.cjs.

- An invalid publication revision is refused and changes nothing.
- Aggregates by date range, application type and weekday; the cache is dropped when a filter changes.
- A view draws only when on screen; a drawing that fails says so.
- The drill-down of one application shows its own figures and closes back to the window.
- Durations and dates as written; a user-made application type keeps its id across languages.

#### Agent E

Sources: `metrics_apps/cards.js`, `metrics_answer_parts.js`, `metrics_numbers.js`, `metrics_typing/format.js`, `metrics_typing/key_tokens.js`, `metrics_typing/answers/answer_parts.js`, `metrics_typing/answers/finger_names.js`.
New tests: `test-mutation-metrics-figures-*.cjs`.
Imitate: test-metrics-number-locale.cjs, test-keystats-token-encoding.cjs.

- Each fact of the screen-time cards: streak, goal (edit and keep), records, switches, top key.
- Numbers, percentages and durations in French and English; compact form from a million with the exact value on hover.
- Key sequences, shortcut chips and their modifier order; user text is escaped.
- A stored n-gram key splits into markers, « [[ » and characters (token_encoding_vectors.json).
- Answer sentences filled with their values; the trend of a series of days.

#### Agent F

Sources: `metrics_typing/find_bar.js`, `metrics_typing/main.js`, `metrics_typing/heatmap_win.js`, `metrics_typing/hotstring_habit.js`, `metrics_typing/hotstring_usage.js`, `metrics_typing/time_axis.js`.
New tests: `test-mutation-metrics-tools-*.cjs`.
Imitate: test-metrics-hotstrings.cjs, test-windows-metrics-range-bridge.cjs.

- Find: matches counted « i / n », next and previous, a new query scans again, close removes the marks.
- Escape closes one thing at a time: help, then find bar, then application window; keyboard shortcuts.
- PC scancodes translate to the keycodes of the geometry on Windows and Linux, not on macOS.
- Hotstring card: totals, growth, time saved, ranking; the usage request is asked once, only when the card is seen, and its triggers are never saved.
- Time axis ticks and labels in the interface language, across midnight and daylight saving.

### Suspected bugs

None established by the measure; it only runs the existing checks.

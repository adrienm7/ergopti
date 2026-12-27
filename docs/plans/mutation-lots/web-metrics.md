# Mutation lot: web-metrics

Pages of the typing and application statistics. Branch `mutation/web-metrics`. Tests: JavaScript. Rules: [README.md](README.md).

## Work to do

Measured on 2026-12-26 at 17:59 (Paris time): 1,691 mutants of the 12,140 judged in the files a check loads, 457 killed (**27 %**), 1,114 survived, 120 that no check executes. Files judged almost in full: 7 of 24; in the others the score is that of a sample spread over the file. Files no check loads: 0. Survivors: [web-metrics.survivors.tsv](web-metrics.survivors.tsv) (state `uncovered`: no check executes that place; `survived-partial`: still alive after 45 s of checks, not judged further).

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

The first command traces the checks the lot's configuration lists (about two minutes, kept in `.mutation-cache/web/`), then judges every mutant. A new test must be named `tools/test/test-mutation-*.cjs` to be picked up; after **editing** any traced check, add `--retrace`; `--all-checks` searches the whole suite again (15 minutes). `--sample=50` gives a first estimate. The second command prints « file, mutants, judged, score, survived, not executed, checks » and writes the survivors to `.mutation-cache/web-metrics.survivors.tsv`. The lot is done when every file reads 100 % without `--sample`. A test must evaluate the real file (`vm` or `require`), never read its text to assert on it. One measurement per checkout at a time.

### State per file

| File                                     | Mutants | Judged | Score | Survived | Not executed | Checks |
| ---------------------------------------- | ------: | -----: | ----: | -------: | -----------: | -----: |
| `metrics_typing/data.js`                 |    4270 |     60 |   7 % |       56 |            0 |     19 |
| `metrics_typing/table.js`                |    2496 |     60 |  12 % |       53 |            0 |      7 |
| `metrics_apps/state.js`                  |     940 |     60 |  32 % |       41 |            0 |      6 |
| `metrics_typing/state.js`                |     899 |    289 |  11 % |      258 |            0 |     11 |
| `metrics_apps/cards.js`                  |     609 |     60 |  10 % |       54 |            0 |      4 |
| `metrics_typing/heatmap_win.js`          |     356 |     60 |  67 % |       20 |            0 |     12 |
| `metrics_apps/main.js`                   |     290 |     60 |  32 % |       26 |           15 |      4 |
| `metrics_typing/format.js`               |     274 |     60 |  13 % |       52 |            0 |     10 |
| `metrics_apps/modal.js`                  |     230 |     60 |   0 % |        0 |           60 |      3 |
| `metrics_typing/hotstring_habit.js`      |     225 |     60 |  63 % |       22 |            0 |     10 |
| `metrics_typing/find_bar.js`             |     204 |     60 |   0 % |       60 |            0 |      7 |
| `metrics_typing/main.js`                 |     186 |     60 |   5 % |       57 |            0 |      6 |
| `metrics_apps/helpers.js`                |     180 |     60 |  62 % |       23 |            0 |      6 |
| `metrics_typing/modal.js`                |     170 |     60 |  32 % |       41 |            0 |     10 |
| `metrics_typing/time_axis.js`            |     168 |     62 |   0 % |       62 |            0 |      5 |
| `metrics_typing/filters.js`              |     154 |    154 |  29 % |      110 |            0 |     12 |
| `metrics_typing/maintenance.js`          |     108 |    108 |  64 % |       39 |            0 |      7 |
| `metrics_typing/hotstring_usage.js`      |     105 |     60 |  70 % |       18 |            0 |      6 |
| `metrics_answer_parts.js`                |      98 |     60 |   7 % |       11 |           45 |      6 |
| `metrics_numbers.js`                     |      59 |     59 |  54 % |       27 |            0 |     11 |
| `metrics_typing/table_rows.js`           |      52 |     52 |   4 % |       50 |            0 |      6 |
| `metrics_typing/key_tokens.js`           |      43 |     43 |  77 % |       10 |            0 |     10 |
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

## Status, 27 December, 05:00 (Paris)

Last measure (27 December, after merging `dev`), stopped before the end of `data.js`:
96.8 % on 11,394 of 12,157 mutants (366 survivors, one uncovered). `web-metrics.survivors.tsv`
is the earlier complete report (96.2 %); judge `data.js` to the end to refresh it.

`web-metrics.equivalents.tsv` gives a reason for each survivor judged so far, `data.js` included.
A second reader made one short pass: most of `data.js` between lines 1600 and 2200,
`hotstring_usage.js`, `format.js` and part of the app pages are still unreviewed.

New tests: `tools/test/test-mutation-metrics-*.cjs` and `test-mutation-screen-time-state-*.cjs`.

Second reading, 27 December evening (two fresh readers for each of the 367 entries of
`web-metrics.equivalents.tsv`; the line numbers of `table.js` there are 4 above the current file from line 506
on, written before `f66cc8fdeb`). Refuted, each with the input that shows it (write the test, or settle which
occurrence survives from the measure's offsets first, since several lines hold the same literal twice):

- `metrics_apps/cards.js` 54 and 89 (`0` to `1`): a total of 1 ms shows « 0 % » for the active share and the
  productivity score. 126 (`sessions.count > 0` to `true`, `>` to `>=`): an active session total with no
  session count shows a mean of Infinity.
- `metrics_typing/data.js` 1092, 2601, 2694, 2727 (`0` to `1` in `x > 0 ? … : 0`): one bigram, one word typed
  once, one delay, one burst; 2697 (`0` to `1`): Linux rounds `sum` and `sumsq` apart (`sqlite_writer.lua`
  lines 1673 and 1674), so one delay has a variance; 2562 (`15` to `16`) if it is the bucket value. Only with
  data no driver writes (a count of `1e309`, a NaN count, a negative or fractional burst bucket): 1303,
  2601 and 2727 (`true`, `>=`), 2723, 3351.
- `metrics_typing/heatmap_win.js` 294 (`&&` to `||`): a `sc_kb` that is not an object drops the key counts.
- `metrics_typing/table.js` 440 and 1647: a key-code named `constructor`, which `merge_dict` keeps on purpose,
  reaches `KEY_POSITIONS` and `KEY_FINGER` as the inherited `Object` function; with a search typed the table
  stops drawing (`build_searchable_key` calls `toLowerCase` on it). **Likely a real bug: look up those tables
  with `Object.hasOwn`.** 623 (first `!`): a `[F16]` key disappears if it is not the second `!` that survives.
  1531, 1532, 1535, 1536 (`';'` to `''`): only the raw `style` text of the tooltip cell loses its last `;`.
- Reasons to reword: `metrics_apps/state.js` 548 and 559 (`day_first` and `day_last` are written, never read),
  `metrics_typing/format.js` 273 (`cfg` is read only under `is_mod && cfg`), `table.js` 1725 (space is
  already a control label), 1840 (`format_number` reads « 1.00 » and « 1.000 » alike).

Left: finish the measure of `data.js`; settle the survivors with no reason; refute the
equivalents not yet reread; `verify-change --range=origin/dev..HEAD`; then remove this page and its TSVs.

Fixed with a red test, on the three systems (shared pages): find in page lost a match
redrawn after the current one; key popups, row count and finger distance note were
French in every language; a popup closed a bold tag it had not opened; a bracketed
control character was listed as a character; a key labeled outside the basic plane
listed no following letters; a key labeled outside the basic plane was ignored by the
finger figures; a dotted capital key listed no following letters.

To check: the SFB card's hotstring share may also count other synthetic text
(`data.js`, `item.o`).

To resume: the measure scripts and `web-metrics.web.json` are on
`origin/mutation/measure-web` under `tools/mutation/modules/` (use them, do not commit
them); run as a user with the pinned Node,
`node tools/mutation/modules/web-lots.measure.cjs web-metrics.web.json --retrace`.
Every new test needs its `package.json` script, its `suite.json` entry and
`npm run record:check-scans -- --moved-since=origin/dev`, or the pre-push hook refuses it.

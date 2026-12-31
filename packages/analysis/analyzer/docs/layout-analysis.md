<!-- packages/analysis/analyzer/docs/layout-analysis.md -->

# Layout analysis engine

One engine measures a keyboard layout on character n-gram counts, for the
`/studio` page of the site and the Ergopti Lab window of Ergopti+ (Windows,
macOS and Linux: the window is the same shared WebView page on every system, so
no system lacks it). The study it is built from, with the sources of each
definition and of the default weights, is
[packages/analysis/analyzer/docs/layout-analysers/report.md](layout-analysers/report.md).

## Files

| File                                                                        | Role                                                                                                                        |
| --------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `packages/analysis/analyzer/src/common/analysis_engine.js`                  | The engine: classic script, global `LAYOUT_ANALYSIS`, no DOM, no fetch.                                                     |
| `packages/analysis/analyzer/_generated/analysis_data.js`                    | Generated global `LAYOUT_ANALYSIS_DATA`; load it first. `npm run codegen:layout-analysis-data:js`.                          |
| `packages/analysis/analyzer/catalog/common/analysis_model.json`             | Fingers, home keys, lateral and outer keys, keyboards, keyboard formats, ideal finger load, form factors, shortcut letters… |
| `packages/analysis/analyzer/catalog/common/score_weights.json`              | The default weights of the global score (one source).                                                                       |
| `packages/analysis/analyzer/catalog/common/layout_library.json`             | The imported layouts (alphabetic blocks, or whole layouts), their source, and the files left out with the reason.           |
| `packages/analysis/analyzer/catalog/common/sources.json`                    | The references behind every metric and sourced value, shown by the « i » popovers.                                          |
| `apps/ergoptia/src/common/tests/corpus/layout_analysis/metric_vectors.json` | Hand-computed reference vectors; `npm run test:layout-analysis-engine`.                                                     |
| `packages/analysis/analyzer/src/common/shortcut_typing/shortcut_typing.js`  | A text typed with the user's Ergopti+ shortcuts ([Typed with the Ergopti+ shortcuts](#typed-with-the-ergopti-shortcuts)).   |
| `packages/analysis/analyzer/src/web/shortcut_typing/shortcut_option.js`     | The option the Comparer, the editor's panel and the Optimizer share (same section).                                         |
| `packages/analysis/analyzer/_generated/hotstring_catalogue.js`              | Generated hotstring sections it types with; `npm run codegen:hotstring-catalogue:js`.                                       |

Key geometry comes from `packages/layout/layouts/src/common/data/keycodes/physical_keys.json`; the
registry layouts and the reference QWERTY and AZERTY join the library through
the layout composer's reader (`tools/lib/layouts/layout-composer.cjs`), converted by
that reader's own `libraryLayout`.

The library imports four collections (`sources` in `layout_library.json`):
Oxeylyzer's, cmini's and genkey's layouts as alphabetic blocks (`keys`, base
characters of the three letter rows), which the codegen completes with the US
number row and Shift pairs (`tools/build/import-genkey-layouts.cjs <genkey
checkout>` re-encodes genkey's files through the Studio's `fromGenkey`, and
lists its generation template, a file with a key off the three rows and each
duplicate in `not_imported`), and Keyboard Layout Analyzer's built-in layouts as whole
layouts (`rows`, every key and level its file states), taken as they are.
`tools/build/import-kla-layouts.cjs <KLA checkout>` re-encodes KLA's files
through the Studio's own reader (`fromKla`). A file is left out, and listed in
`not_imported` with its reason, when it has characters on keys the library's
keyboards have no code for (a modifier key other than the optional keys and
Caps Lock), places a letter twice, or has the same letters
on the same keys and the same digits as a layout already in the library
(`same_as`); a duplicate only credits that layout when it has no credit. The
codegen refuses a `same_as` the library does not hold. What the rules cannot
find is stated in the importer, so a rerun reproduces the library: files left
out by judgment with their reason and replacing layout (`LEFT_OUT`),
duplicates whose entry names the XKB layout replacing them or the layout they
repeat beyond a copy (`STATED_DUPLICATES`), and an entry's fields the import
does not produce (BvoFRak's `dead_keys`), kept from the library; credits are
replaced at their place. `tools/test/test-layout-formats.cjs` reruns it on its
KLA fixtures and compares their entries with the library's.

The KLA reader reads an ErgoDox or KLAnext matrix file's thumb keys onto the
model's thumb keys when one of them types a letter, a digit or a punctuation
mark: each thumb's keys, by the file's own finger, the big keys first, the
space included (never the shared space bar); a key holding only the capitals
of another thumb key's letters becomes its Shift levels (Hands Down's « T »
beside « t »), a key drawing only an action sign (⌦, ⇞) stays unread, and a
key beyond its thumb's codes is named. A file with only the space on its
thumbs reads as before. The KLA writer puts such a layout on KLA's ErgoDox
board, which KLA and KLAnext both read. On 2026-11-19 the files left out for
a thumb letter were read again this way (51 layouts, study section 13): a
letter counts on any level, and such a file is taken even when symbols of
its ErgoDox outer keys have no code (they count as unsupported). An
alphabetic block may state its space key (the space on a thumb key); the
codegen then adds no space bar.

`tools/build/import-kalamine-layouts.cjs <folder of checkouts> [--check]`
re-encodes the Ergo-L family (the Ergo-L repository's keymaps and the
earlier versions its history keeps, Erglace, Ergaie and Colemak French
Touch from their authors' repositories) through the Studio's
`fromKalamineJson`, each file read with `git show` at a pinned commit and
checked against its SHA-256. A TOML without its JSON is built by `kalamine
build` once the run has rebuilt the Ergo-L repository's own
`erglace_jf.json` from its TOML, so another Kalamine fails instead of
re-encoding. An entry keeps every dead key's rules but the compositions the
codegen makes (`composeAccent`), and a rule entering another state with that
state's whole table (Ergo-L's 1DK typed twice enters the diaeresis); a rule
entering a state without rules is dropped. A version with the letters and
digits of a later one is listed in `not_imported`.

A page loads, from the `common/ui/<page>/` folder:

```html
<script src="../layout_analysis/_generated/analysis_data.js"></script>
<script src="../layout_analysis/analysis_engine.js"></script>
```

## API

All functions are on `LAYOUT_ANALYSIS`. Every invalid input throws.

- `ngramsFromText(text)` → `{chars, bigrams, trigrams, breaks}`: counts of 1-,
  2- and 3-character tokens (Unicode code points, case and spaces kept). Line
  breaks and tabs cut the text: no n-gram of the main tables spans them and
  they are not counted there. `breaks` holds, apart, the n-grams of the whole
  text that contain a line break (CR LF and CR read as LF) or a tab, for the
  analyzers that type Enter and Tab (KLA, KLAnext); our own metrics never read
  it. Main tables and `breaks` together count every n-gram of the text.
- `prepareNgrams(ngrams)` → the tables as arrays, cached per object. Call it
  once per corpus and pass the result to every analysis: this is what makes a
  comparison instant. A table's `analysers` (the counts only a text gives some
  analyzers, `LAYOUT_ANALYSER_SCORES.textTables`,
  [analyser-scores.md](analyser-scores.md#api)) is kept as is.
- `hashText(text)` → FNV-1a 32-bit hex, the cache key of a corpus's tables.
- `libraryLayouts()` → the library (registry, reference and imported layouts).
- `layoutFromRows({id, name, rows, dead?, command?, fingering?})` → a checked
  layout. `rows` maps a KeyboardEvent.code to four cells
  `[base, shift, altgr, shift_altgr]`; a cell is a string, `null` or
  `{dead: "<state>"}`. `dead` maps a state to `{typed: output}`, where output is
  a string or `{dead: "<next state>"}` (chains). A key `dead:<state>` stands for the
  dead key that enters `<state>` pressed in this state (Ergo-L's 1dk twice). `command` maps a code to the
  letter its Ctrl/Cmd shortcut uses when it differs from the base layer.
  `fingering` is `standard` or `angle`. A layout with more levels (Neo's Mod3
  and Mod4) declares them as `levels` and `modifiers` (« Levels » below), and
  its rows have one cell per level.
- `LayoutComposer.libraryLayout(source, codes)` → the same shape from a layout
  composer source (`LayoutComposer.parseSource` of a `.keylayout`, or
  `referenceSource`): the way the Studio analyses the layout being edited (its
  compiled `.keylayout`).
- `defaultIdealLoad()` → a copy of `ideal_finger_load`; `idealLoad(load)` →
  `load` checked (the eight fingers, finite shares ≥ 0, summing to 100 within
  0.05, each hand keeping index ≥ middle ≥ ring ≥ pinky in the order
  `model.ideal_finger_load_hands` gives); a refusal is an `AnalysisError` with
  a stable `code` (`ideal_load_fingers`, `ideal_load_share`, `ideal_load_sum`,
  `ideal_load_order`) and the `values` its message names.
- `defaultShortcuts()` → a copy of `{letters: shortcut_letters, ease:
shortcut_key_ease}`; `shortcuts(table)` → `table` checked (the model's
  letters and keys, no others; usefulness 0 to 10, ease 0 to 1), refused as
  `shortcuts_not_object`, `shortcut_letter_unknown`, `shortcut_letter_value`,
  `shortcut_key_unknown` or `shortcut_key_value`.
- `defaultFormFactorWeights()` → each `form_factors` weight;
  `formFactorWeights(weights)` → `weights` checked (every form factor, no
  other, each ≥ 0, not all zero), refused as `form_weights_not_object`,
  `form_factor_unknown`, `form_factor_weight` or `form_weights_zero`.
- `analyse(layout, ngrams, {keyboard?, weights?, idealLoad?, shortcuts?, formWeights?, profile?, keyGroups?, typing?})` → one
  result (`idealLoad` replaces the default target of `finger_imbalance`,
  `shortcuts` the table of `shortcut_left`, `formWeights` the weights of
  `compact_fit`;
  `keyGroups: true` counts every key's worst groups for every event, below;
  `typing: 'fixed'` types every character its cheapest way out of context, the
  path the best one is compared with, `'best'` (the default) is described in
  [Ways of typing](#ways-of-typing)):

  ```js
  {
    layout: {id, name, origin, source, language},
    keyboard: 'iso',                 // iso | iso_angle | ansi | ortho
    metrics: {sfb: 0.97, ...},       // every metric below, by id
    fingers: {lp, lr, lm, li, lt, rt, ri, rm, rr, rp},  // % of all presses
    fingerShares: {lp, lr, lm, li, ri, rm, rr, rp},     // % of the non-thumb presses
    idealLoad: {lp, ..., rp},        // the ideal load finger_imbalance used
    hands: {left, right},            // % of the presses, thumbs apart
    rows: {number, top, home, bottom},
    trigramClasses: {roll3_in, roll3_out, alternation, redirect, roll_mixed, same_finger},
    keys: {KeyE: {presses, sfb, sfs, lsb, scissors, redirect, cost: {metric: part},
                  worst: {event: [[[codes], %], ...]}}, ...},
    coverage: {typed, presses, unsupported, unsupportedChars: {char: count}, bigrams,
               trigrams, missingKeys, missingRequired: [char, ...]},  // presses: every press, modifiers included
    incomplete: false,               // a required character missing (below)
    typing: {mode, cost, alternatives, changed, paths, chords},  // Ways of typing
    simplicity: {accents, pairs, digits},  // each {value, measured} or null
    score: {total, reference, mark, contributions: {metric: points}, weights},
    referenceBasis: {id, metrics, parts}  // QWERTY's measures: Mark
  }
  ```

  `typing.cost` is the points the keystroke metrics take along the path typed
  (what the choice minimizes), `alternatives` the corpus characters with
  several ways, `changed` the % of the typed characters typed otherwise than
  their cheapest way alone, `paths` each such character's ways
  (`{kind: direct|shift|altgr|dead|chord|substitution, steps: [[code, level]],
count}`), `chords` the multi-character outputs used with their counts.

  `keys` feeds the Studio's live heatmaps: each key's share of the presses and
  the share of the bigrams (`sfb`, `lsb`, `scissors` full and half) or trigrams
  (`sfs`, `redirect`) it takes part in. `cost` holds, for each metric of `KEY_COST_METRICS`
  (the events `KEY_EVENTS` = `sfb`, `sfs`, `lsb`, `scissors`, `half_scissors`,
  `redirect`, `redirect_bad`, then `distance`, `finger_imbalance`,
  `pinky_load`, `outer_column`), the part of that metric's value the key
  causes: each event is shared equally between the keys it involves (two for
  a pair or a skipgram, three for a redirect), the distance is the key's
  reach times its presses, and `finger_imbalance` goes to the keys of the
  fingers above their ideal load, in proportion to their presses; the keys'
  parts add up to the metric (pinned by `test-layout-analysis-engine.cjs`).
  `worst` lists, for each event, the key's three heaviest groups: the other
  key of a pair, or the two others of a redirect, with the share of the
  bigrams or trigrams. The SFB groups are always counted; the others only
  with `keyGroups: true`, because counting them for the whole library costs
  about 40 % of a ranking (one layout, as the editor asks, costs nothing
  visible).

  The events shown but not scored (`KEY_INFO_METRICS`, empty since `row_jump`
  was weighed on 2026-11-21) are shared over their keys the same way, in
  `cost` and `worst`, but stay out of `KEY_COST_METRICS` and of the points a
  key costs. `grades` holds the key's part of each grade of the counted graded
  metrics (`sfb`, `row_jump`; [Graded costs](#graded-costs)), shared
  the same way, and `finger` the type of its finger (the travel's grade).

- `bigramMatrix(layout, ngrams, {keyboard?, profile?, weights?, grades?, typing?})` →
  `{keyboard, bigrams, keys, pairs}`: every key pair the layout makes, the key
  bigrams of the stream `analyse()` types (its chosen ways) without a thumb
  key (the ones every bigram metric is a share of). `keys` lists the keys of a
  pair, the busiest first;
  each pair `{keys: [first, second], count, share, events, points}` gives its
  share of the bigrams (%), the counters the engine's one visitor raises for
  it (`sfb`, `lsb`, `scissors`, `half_scissors`, `row_jump`, `roll_in`,
  `roll_out`, `hand_change`, `repeat`) and its score points, Σ sign × weight ×
  grade × share over those metrics (the grade of its kind of SFB or row jump,
  1 for the others). The pairs add up to `analyse()`'s bigram metrics
  and their part of the score (pinned by `test-layout-analysis-engine.cjs`).
- `countWords(text, n?, into?)`, `wordTable(counts)`, `wordsFromText(text)`:
  the word table of a text. A word is a run of letters and combining marks
  (Unicode L and M) folded to lower case; an apostrophe, a hyphen, a digit or
  a space ends it, and a one-character word is dropped (no key pair to
  measure). The table keeps the `WORD_TABLE_SIZE` (1,000) most frequent words.
- `wordEfforts(layout, words, {keyboard?, profile?, weights?, grades?, typing?})` →
  `{words, unsupported, mean}`: each word typed alone, as `analyse()` types a
  text, and its **effort**: the points the score would take off a text made of
  that word only, Σ weight × value over `WORD_EFFORT_METRICS` (`sfb`, `sfs`,
  `lsb`, `scissors`, `half_scissors`, `pinky_ring`, `row_jump`, `redirect`,
  `redirect_bad` as shares of the word's own key bigrams or trigrams,
  `distance` in mm per character and `sfb_distance`), a graded metric by its
  graded value.
  The loads (finger, pinky, outer column) belong to a whole text and are left
  out. `words` is hardest first, each `{word, count, effort, parts}`;
  a word with a character the layout cannot type goes to `unsupported`;
  `mean` is the effort averaged over the occurrences.
  `effortDistribution(words, bins)` spreads those occurrences over equal
  ranges of effort from 0 to the hardest word's.
- `traceText(layout, text, {keyboard?, profile?, weights?, typing?})` →
  `{keyboard, chars, keys, pairs, triples, counts, bigrams, trigrams,
unsupported}`: a text of at most `TRACE_MAX_CHARS` (2,000) code points typed
  keystroke by keystroke (the Comparer's « Trace » tab, an idea seen in the
  Layouts Wiki playground). Each character's way is the one `analyse()`
  chooses on that text (`typing` as there): `chars` gives its `kind`
  (`direct`, `shift`, `altgr`, `dead`, `substitution`, `null` when untyped
  or a break), its `steps` `[code, level id, level index]`, the modifiers
  `held` for it by name (the level's prefix: « Shift », « AltGr », « Mod3 »)
  and its indexes in `keys`, the stream of presses each with its finger.
  `pairs` and `triples` are every consecutive key pair and triple of the
  stream with the events the stream visitor raises for it
  (`TRACE_PAIR_EVENTS`, `TRACE_TRIPLE_EVENTS`), `counts` their totals; a line
  break, a tab or an untyped character cuts the stream, as in the n-gram
  tables. The counts as shares of `bigrams` and `trigrams` are `analyse()`'s
  metrics on the same text, to the last bit (`test-layout-analysis-views.cjs`).
  Chords (multi-character outputs) are not traced: each character is typed
  on its own.
- `movementTable(layout, ngrams, {keyboard?, profile?, weights?, typing?})` →
  `{bigram, skipgram, bigrams, skipgrams}`: each pair class of
  `MOVEMENT_CLASSES` (the trace's pair events) as a share of the adjacent key
  pairs and as a share of the skipgrams, the first and last keys of every key
  trigram classified as if adjacent (an idea seen in the Layouts Wiki
  playground's « Movement » view). The bigram column is `analyse()`'s metric
  of each class; the skipgram column is shown only (our `sfs` keeps its own
  definition). `MOVEMENT_EXTRA` adds the table's own classes, no metric of
  the score: row changes (two fingers of one hand, thumbs aside, on different
  rows), concordant when the longer finger takes the upper row and discordant
  when it takes the lower one. « One layout » shows it folded, with the
  compared layout and the difference. `rhythm.all` and `rhythm.noThumbs` give
  each of `RHYTHM_CLASSES` (alternation, rolls, redirects, bad redirects and
  those whose ends are the same finger) as a share of the key trigrams, then of
  those without a thumb key (`trigrams`, `trigramsNoThumbs`); the « all »
  share of each scored class is `analyse()`'s metric. A second table under the
  movements shows them.
- Movement percentiles (2026-11-25, an idea seen in the Layouts Wiki
  playground, whose views give each value its percentile). « Place among the
  library », in « One layout », measures `movementTable` for every complete
  library layout of the comparison (the user's own left out, at least
  `PERCENTILE_MIN_REFERENCES`), one layout per slice of the page's thread so
  it keeps answering (20 to 60 ms a layout on a large corpus, a status line
  counting them); then each movement and rhythm cell carries a percentile
  chip. `rankAmong(better, references)` places a value (the core of
  `percentiles`, which keeps it for the metrics), `movementBetter(id)` gives
  each class its direction: the metric's, else `MOVEMENT_BETTER` (a
  discordant row change and a same-finger end are costs; a row change as such
  and a concordant one are neither, and their chip is neutral: « higher than »
  instead of « better than », in the text color). Shown, never scored; a new
  comparison or new weights drop the chips until the next request.
- `wordsWithKeys(layout, words, codes, {keyboard?, profile?, limit?})` →
  `{words, occurrences}`: the words of a word table whose key stream (each
  character its cheapest way, the ways compiled once) holds the given two or
  three codes in a row, the most frequent first. The trace's « Corpus words »
  button opens them under each penalized pair or triple (the drill-down of the
  Layouts Wiki playground's Keystrokes and Words views).
- `blendNgrams(parts)` → `{chars, bigrams, trigrams, breaks, words}`: a
  weighted blend of corpora `{ngrams, weight}` (an idea seen in the Layouts
  Wiki playground's corpus blends). Each part is scaled so its characters
  make its weight's share of `BLEND_CHARS` (1,000,000), whatever its size, then
  summed, `breaks` too; the word tables are mixed the same way on their own
  totals and cut to the 1,000 most frequent. The other analyzers' text counts
  cannot be mixed and are left out (their scorers read the tables, as for a
  corpus of counts). A part of weight 0 is skipped; no part, a negative
  weight or all weights 0 throw. The Comparer's « Home » offers it under the
  corpus picker (« Blend corpora »: up to three corpora and their weights,
  built-in ones or, since 2026-11-25, the user's own texts: the pasted text, a
  loaded file, « My typing » once read, each by its keys typed); the blend is
  listed with the user's own texts, its recipe kept with the conveniences
  (mixed again on the next visit when it was the corpus compared and its own
  texts are still listed, else « Blend corpora » says the text is gone) and
  carried in the share link (`blend=<id>:<weight>,…`) only when every part is
  built-in: a blend of the user's own text stays on the device, as the text
  does, and its status line and the copied link's say so.
- `compileQuery(text, {numbers, flags})` → a test over `{name: value}` (an
  idea seen in the Layouts Wiki playground's Boolean filter of its library,
  « year >= 2020 & !has_magic »): comparisons of a value with a number (`<`,
  `<=`, `>`, `>=`, `=`, `!=`; a decimal comma reads as a point), a yes-or-no
  value alone, joined by `&` (`and`) and `|` (`or`), negated by `!` (`not`),
  grouped by parentheses, `&` before `|`. A text that does not read throws a
  `QueryError` with a stable code and its place. The Comparer's filters take
  it as « Values query » over the mark, every metric by its id, `complete`
  and `mine`, listed under the field (« Names you can use »); a query that
  does not read filters nothing and says why and where, never applied in
  part. It is kept with the table's other filters.
- `pareto(points, directions)` → `[{id, layer, front, dominatedBy}]`: the
  Pareto layers of points `{id, values}` over values each `lower` or
  `higher` better (the Comparer's « Pareto » tab, an idea seen in the
  Layouts Wiki playground). A point is dominated when another is at least as
  good on every value and better on one; layer 1 (the frontier) holds the
  points nothing dominates, layer n + 1 those dominated only by layers 1 to n;
  equal points share a layer. An unknown direction, a duplicate id or a value
  missing or not finite throws.

- `keyScoreCost(result, weights?, floors?, grades?)` → `{code: points}`: what
  each key costs the global score, Σ weight × `cost` over `KEY_COST_METRICS`, a
  graded metric by the key's part of each grade (its travel by its finger's
  grade); the keys' points add up to those metrics' part of the score.

- `score(result, weights?, floors?, grades?)` → `{total, reference, mark,
contributions, weights, floors, grades}`; the given weights, floors and grades override the
  defaults metric by metric (see [Global score](#global-score)). A graded
  metric needs `result.parts` (`analyse()` and `scoreSession()` give them),
  the mark `result.referenceBasis` (`analyse()` gives it; a result without
  it is refused): `reference` is QWERTY's total on the same corpus, board
  and settings, `mark` the total's index on it (`markIndex`, [Mark](#mark)).
- `markIndex(total, reference)` → 100 × (2 − `total` / `reference`): the
  mark of a total beside QWERTY's (`reference` < 0); a QWERTY total at or
  above 0 is refused as `mark_reference_cost` ({cost}), a total that is not
  finite too. `diff(a, b).score` compares the marks by their difference.
- `markPercent(gap, base)` → 100 × `gap` / `base`: a difference of marks in
  % of a base mark above 0 (the optimizer's « an existing layout would do
  the job »).
- `measure(layout, ngrams, options)` → `analyse()`'s result without
  `referenceBasis` and `score`: the measures alone, for a caller that reads
  no score on a text where QWERTY may cost nothing (a toy text).
- `defaultWeights()` → a copy of `score_weights.json` (the « restore defaults »
  action); `defaultFloors()` → a copy of its `floors`; `scoreFloors(floors?)`
  → the floors with the given ones, refusing a floor on a metric that has no
  weight or is not lower-is-better, or one below 0 or not finite.
- `GRADES` → each graded table's grades, in order; `GRADE_KINDS` → the
  tables that are no factors (`GRADE_SWITCH`: alternation, `GRADE_RUN`:
  hand_run); `gradeMinimum(table, grade)` → the least value of a numeric
  grade (1 for a run multiplier, else 0); `defaultGrades()` → a copy of
  `score_weights.json` « grades »; `scoreGrades(grades?)` → the grades with
  the given ones (a part of a table keeps its other defaults), refusing an
  unknown table or grade, a factor below 0 or not finite, a switch that is no
  boolean and a run multiplier below 1;
  `flatGrades()` → the grades that weigh each graded metric by its plain
  value ([Graded costs](#graded-costs)).
- `referenceLayout()` → the library id every mark is an index on and the
  ranking's relative view measures against: `reference_layout` of
  `analysis_model.json`, `qwerty` on every corpus (maintainer, 2026-11-23:
  QWERTY is shared by every language, AZERTY is French only).
- `compare(layouts, ngrams, options)` → the results ranked best first, each
  with `rank`: every complete layout before every incomplete one, each group
  by score (`rankOrder`, below).
- `rank(results)` → the same ranking of results analyzed apart (the
  Comparer's text modes analyze some layouts on another table); `rankOrder(a,
b)` → its order, negative when `a` ranks first; a result without a boolean
  `incomplete` is refused.
- `rescore(results, weights, floors?, grades?)` → the same results re-scored
  and re-ranked with new weights, floors or grades, without re-analysis (live
  weight editing). It refuses an access
  weight (`ACCESS_WEIGHTS`) other than the one the results' ways were chosen by
  (`result.typing.access`): those weights change the typing, so the layouts are
  analyzed again ([Ways of typing](#ways-of-typing)).
- `ACCESS_WEIGHTS` → `['modifier_usage', 'altgr_usage', 'dead_key_usage']`;
  `accessWeights(weights?)` → those three, each default replaced by the given
  weight.
- `scoreConfig({weights, floors, grades, idealLoad, shortcuts, formWeights})` →
  the score settings file the Comparer exports (« Import, export and reset » in
  « Réglages du score »): `{format: "ergopti-score-settings", schema_version: 3,
analyser: "ergopti", weights, floors, grades, ideal_load, shortcuts,
form_weights}`, every weight of the score (a metric is in the score when its
  weight is above 0; the access weights among them), every penalty floor and
  every grade. Version 2 (2026-11-19) added the floors and version 3
  (2026-11-21) the graded costs and the `row_jump` weight: an older file is
  refused by its version (`config_version`, checked before any entry), never
  read with guessed values. The same file is a score
  preset: the built-in ones (`LAYOUT_ANALYSIS_SCORE_SETTINGS.presetConfig`:
  balanced, pinkies, rolls, code, forgiving, each documented in
  `score_settings.js`) and the user's own, saved under a name with the
  Comparer's settings. `readScoreConfig(json)` reads such a file whole or not
  at all: an entry missing (`config_missing`, a weight included) or unknown
  (`config_unknown_key`), another format, version or analyzer
  (`config_format`, `config_version`, `config_analyser`), a value of the wrong
  type (`config_weight_type`) or a negative weight (`config_weight_range`) is
  refused, as is an ideal load, shortcut table or form factor weights the
  engine refuses. The app saves the export through its download path
  (`LAYOUT_ANALYSIS_HOST.saveFile`, `source_export`: the Downloads folder on
  Windows, macOS and Linux), the site as a browser download; an import is
  applied and analyzed again (the access weights may change), and « Reset all
  to defaults » restores every score setting with an « Undo ».
- `diff(a, b)` → `{metrics: {id: {a, b, delta, verdict}}, score: {a, b, delta,
verdict}}`: two results side by side, `delta = a − b`, `verdict` `better` or
  `worse` for `a` by the metric's `better`, `same` when equal, `none` for a
  metric shown but not scored. The Comparer's « Compare with » column.
- `layoutSimilarity(a, b, ngrams, {keyboard?, profile?})` → `{weighted:
{sameKey, sameFingerRow}, unweighted: {sameKey, sameFingerRow}, chars,
occurrences}`: how alike two layouts type a corpus, in %. Each corpus
  character is placed where the engine types it out of context (its cheapest
  way, the fixed path of [Ways of typing](#ways-of-typing)): the keys pressed
  and their levels, so a letter moved from the base level to AltGr of the
  same key moves, and a character behind a dead key moves with the dead key.
  `sameKey` is the share typed on the same keys at the same levels;
  `sameFingerRow` the share on the same keys or, press by press, on the same
  finger and row at the same level (a letter moved between the index's two
  columns), each layout on its own board (an angle-mod fingering). `weighted`
  counts each character by its occurrences, so moving « e » weighs far more
  than moving a rare symbol; `unweighted` counts each distinct corpus
  character once. The space is left out (every layout types it on the space
  bar: about a sixth of a text, it would lift every pair alike), as is a
  character neither layout types; one that only one of them types counts as
  moved. The measure is symmetric and gives 100 for two identical layouts; a
  corpus with nothing else than spaces is refused (`similarity_empty`). The
  optimizer reads the weighted `sameKey` first
  ([layout-optimizer.md](../../optimizer/docs/layout-optimizer.md#existing-layouts)).
- `similarityWeights(ngrams)` → `Map` character → occurrences, the space
  left out: the weighting of `layoutSimilarity`'s weighted shares, which the
  optimizer's change penalty shares
  ([layout-optimizer.md](../../optimizer/docs/layout-optimizer.md#change-penalty)).
- `substitutions()` → a copy of the model's `substitutions`: the plain form
  a layout that lacks a typographic character types it as.
- `changePenalty()` → `{presets, defaultPreset, maxWeight}`: the optimizer's
  change penalty settings (`score_weights.json` `change_penalty`), in score
  points per % of the corpus's characters moved.
- `same_finger_factor` of `analysis_model.json` weighs each finger's
  same-finger move in `sfb_distance` (Cyanophage's factors).
- `similarMarkGap()` → `similar_mark_gap` of `analysis_model.json` (default
  0.56 %): the mark gap, in % of the best existing layout's mark, under
  which the optimizer says an existing layout does the job of the one it
  found ([layout-optimizer.md](../../optimizer/docs/layout-optimizer.md#existing-layouts)).
- `scoreSession(layout, ngrams, options)` → `{total, trial(layout) → {total,
changed, walk, compile, compiled, commit()}}`: the global score of layouts
  that change a little at a time (the layout optimizer), equal to
  `analyse(...).score.total` within float rounding. A trial compiles only the
  ways its changed cells and dead-key rules reach (below, Performance) and
  re-walks only the n-grams of the characters whose key sequence changed,
  through the same visitor as `analyse()`; `commit`
  makes the trial's layout the one the next trials are measured from. A
  layout on another board is refused. See
  [layout-optimizer.md](../../optimizer/docs/layout-optimizer.md). The partial walk holds only
  while the current layout and the trial each type every corpus character
  one way (no character with several ways, no chord); otherwise the trial
  walks the whole stream again, exact but at the cost of an analysis
  (below, Performance).
- `compileWays(layout, board, missing)` → `{ways, texts, best, distinct}`:
  each character's ways best first, the multi-character outputs' ways, the
  cheapest way of each (`compileLayout` returns that map), and the number of
  distinct characters typed.
- `typingPlan(layout, ngrams, options)` → `{board, chords, ways,
choose(before, token, after)}`: how a corpus is typed, so a text can be
  typed exactly as the tables are (the gate's reference stream).
- `typingRows(result, layout, limit?)` → the « typed via » rows the pages
  show: each concerned character with its ways written with the layout's own
  characters (« AltGr+o », a dead key as `[state]`) and their shares.
- `metricDigits(id)` → the decimals a page shows a metric with.
- `METRICS` → `{id: {unit, better, of}}`; `better` is `lower`, `higher` or
  `none` (shown, not scored); `unit` is `%`, `mm` or `chars` (a count).

### Keystats input

The app passes the sums of the keystats tables over the chosen dates and apps
as plain counts (`ngram_chars`, `ngram_bigrams`, `ngram_trigrams`, column `c`
summed per `token`): `{chars: {token: n}, bigrams: {...}, trigrams: {...}}`.
No text leaves the machine and none is needed. Worker T owns that bridge.
Since schema 2 of `common/metrics/data/studio_ngrams.json` the payload holds
two texts: the top-level tables are the keys typed (each count minus its
hotstring, AI and other synthetic sources), and `final` the same tables with
every source counted, the text the user wanted (« Text modes », below).

## Model

**Keystrokes.** A character is typed by a key on a layer, by a dead key (itself
on a layer, possibly chained) followed by the key of the character it composes
with, or as part of a key or dead-key rule that types several characters at
once. When a layout offers several ways, each occurrence is typed the way that
costs least in its context ([Ways of typing](#ways-of-typing)); out of context
the cheapest is the one with the fewest presses, a press costing 1 and each
held modifier 0.5. A typographic character the layout lacks is typed as its
plain form (« » “ ” „ → ", ’ ‘ → ', – — → -, … → ..., no-break spaces → space;
the Kalamine rule), but does not count as covered. A character with no way is
**unsupported**.

**Incomplete layouts** (maintainer, 2026-11-17). A layout that cannot type one
of the model's `required_characters` on the chosen keyboard (the space, each
letter a–z and each letter A–Z, every case checked on its own: « a » without a
way to type « A » is missing « A ») is **incomplete**: `result.incomplete`,
with `coverage.missingRequired` in the model's order. It ranks after every
complete layout, whatever its score, in the Comparer's chart and table and in
the editor panel's rank, and says what it lacks. The proportional `unsupported`
penalty alone let an unusable layout rank well (Ergopti without k, w and z lost
2 points). Any way counts (a dead key, a chord, another level); a typographic
substitute does not. Accented letters, digits, punctuation and symbols only
take the `unsupported` penalty, so the English layouts stay ranked normally on
a French corpus. The set is layout data, not corpus data: a letter the corpus
never uses is still required. On a board that lacks keys, the characters on
them are missing too (Ergopti has no « z » on a Corne).

**What is cached.** A corpus, a pasted text or the keystats store is reduced
once to layout-independent counts: characters, character bigrams and character
trigrams (no text). The distance-2 character pairs that the
same-finger skipgram metric needs are the first and last characters of those
trigrams, so they need no table of their own. Whether a pair is an SFB, a
skipgram, a roll, an alternation or a redirect depends on the layout: that
classification happens when a layout is scored, by mapping the cached n-grams
onto its keys. Every built-in corpus also ships its word table (`wordsFromText`,
the 1,000 most frequent words, a few kilobytes) for the effort per word; a
count table brings the one its importer counted from the same sentences or
list; a pasted text gets one the same way, and the keystats send none.

**Key n-grams.** The key bigrams and trigrams are those of the stream of
expanded keystrokes. They are rebuilt exactly from the character tables: the
pairs inside a character's sequence come from its unigram count, the pair
across two characters from their bigram, and the trigrams across three
characters from their trigram. An unsupported character drops the n-grams it is
in. Modifiers are held, not pressed in the stream: they count in finger load,
distance, `modifier_usage` and `altgr_usage`, not in bigrams or trigrams. A
dead key is pressed: it is a key of the stream on its own finger, in the pairs
and trigrams with the keys before and after it.

**Keyboards.** `iso`, `ansi` and `ortho` (ISO geometry with the row stagger
removed), `iso_angle` (the angle-mod fingering: Z by the ring finger, X by the
middle, C by the index). An angle-mod library layout analyzed on `iso` uses
`iso_angle`. Fingers: `lp lr lm li lt rt ri rm rr rp`. The space bar is
pressed by the left thumb and Digit6 by the right index (maintainer,
2026-11-14). Shift is pressed by the pinky of the other hand (ShiftRight for a
left-hand key), AltGr by the right thumb. The **order** of a finger runs from the pinky (0) to the index (3);
moving to a higher order is **inward**.

**Optional keys** (decided by the agent on 2026-11-24, to review by the
maintainer). Tab, Enter and the right Control (`optional_keys`) are typing
keys of the row-staggered boards for a layout that types on one of them
(KLA's TypeMatrix and BvoFRak put q on Tab, Arensito à on Enter, AOEYK \ on
the right Control), on the left pinky, the right pinky and the right pinky.
`keyboard()` leaves them out; `layoutKeyboard(layout, id)`, the board
`boardFor` measures on and the pages draw, keeps them only for such a layout,
so every other layout's board, values and drawings are those it always had
(the 787 layouts on the eleven keyboards on Don Quichotte, bit for bit). The
optimizer moves characters only between its start layout's keys, so it
offers them only when the start types there, and its score session keeps the
start's board when a trial empties Tab (an unpressed key changes no metric).
ISO Enter is measured on its lower part, level with the home row. Caps Lock,
a held key, is a typing key for a layout that holds no level there
(TypeMatrix's a): it keeps its place at its right end and counts as no
lateral key, and a layout holding a level there still may not type on it
(the check runs for every copy of its levels, the optimizer's trials
included). The split and column boards have no such keys: a character there
is on a key they lack.

**Levels.** A layout has four levels unless it declares its own: `levels` lists
each level as `{id, shift?, hold?}`, `hold` naming the modifiers it holds
besides Shift, and `modifiers` gives each one a `label` (« Mod3 ») and the keys
that hold it for a key of the left hand (`for_left_hand`) and of the right hand
and the thumbs (`for_right_hand`), first the one pressed, then the one a board
without it presses. The first four levels keep the default shape (none, Shift,
a modifier set, Shift with that set), so the readers, exports and other
analyzers that know four levels read them as base, Shift, AltGr and
Shift+AltGr; the others follow (the Neo family: Mod3 on Caps Lock and the ISO
key left of Enter, Mod4 on the key right of left Shift and on AltGr, held by
the other hand; Mod3+Mod4 is level 6). A held modifier is costed as AltGr is:
its key is pressed once per character (finger load, distance,
`modifier_usage`, `altgr_usage`, which counts every modifier held but Shift),
never in the bigrams or trigrams, and each adds `MODIFIER_COST` to the way's
cost. A level whose modifier has no key on the board (Neo's Mod3 on the Corne)
types nothing there. Caps Lock is in the fingerings as a key only held
(`held_keys`), so a board may lack it; a modifier key the layout types on is
refused. The default levels hold AltGr on `modifier_keys.altgr` for both
hands, and declaring them again with an empty fifth level measures every
library layout exactly as before (`tools/test/test-layout-analysis-engine.cjs`,
section 18).

**Boards.** Besides the row-staggered `iso`, `iso_angle`, `ansi`, `jis`, `abnt`
and `ortho`, the keyboards include `corne`, `planck`, `ergodox`, `moonlander` and
`kinesis_advantage` (`board_geometries.json`).

- `jis` (Japanese 106/109 keys) and `abnt` (Brazilian ABNT 2) take their positions from
  `packages/layout/layouts/src/common/data/keycodes/keyboard_forms.json`, the ISO board with the keys each
  moves or adds, and the standard fingering with their own keys (`extra_fingers`: Yen and
  Ro on the right pinky). JIS has no ISO key left of Z. The Comparer ticks the ISO
  variant of a family for them (`layout_geometry`). Adding them changed no ISO or ANSI
  result (`library_golden.json` unchanged).

- Each board records the center of each key in key units, its logical row,
  its default finger and each finger's home key.
- The row is the key's rank in its column, so a column stagger keeps its real
  height for distances while rows and scissors count along the column.
- They were imported from QMK's layout files and default keymaps, with
  ShiftRight and AltGr placed on free keys where the keymap has none.
- A key code a layout uses but the board lacks (a 36-key board's number row)
  is listed in `result.coverage.missingKeys`, and its characters count as
  unsupported.
- A profile's base fingering applies to the row-staggered boards only.

**Thumb keys** (the keys decided by the agent on 2026-11-19; their effort
and pairs by the maintainer the same day). Besides the space bar, the thumbs have their own keys
(`thumb_keys`), named by the JIS keys around the space bar: NonConvert for
the left thumb, Convert and KanaMode for the right. Only the boards that have
them physically measure them: JIS (its own keys, `extra_fingers`) and the
Corne, Planck, ErgoDox, Moonlander and Kinesis boards, on free thumb keys
beside the space bar and AltGr (`board_geometries.json`, « placed »). ISO,
ANSI, ABNT and `ortho` have none, nor has the angle mod (a fingering of the
ISO rows): a layout with a letter there is incomplete on them, like a 36-key
board's missing number row.

- A layout that puts a character on a thumb key types its space there too,
  on the thumb its author gives it, never on the shared space bar: on a
  split board Space is the left thumb's (the right one's on the Kinesis), so
  the space bar beside a thumb letter would put both on one thumb.
- **The left thumb types on one key** (maintainer, 2026-11-21: on a real
  keyboard its second key is Alt, or Cmd on macOS, and the others are
  further away and uncomfortable): the key a layout types its space on when
  it is the left thumb's, else the one it rests on (NonConvert, then the
  space bar) when the layout uses it, else the one it uses
  (`leftThumbKey`). Its other keys are no typing keys for that layout:
  `boardFor` takes them off the board, so a character there is on a key the
  board lacks (`missingKeys`, unsupported; a letter makes the layout
  incomplete), and the optimizer moves nothing onto them
  (`spareThumbKeys`). The right thumb keeps Convert, KanaMode and AltGr. So
  a layout with the space on a split board's Space and a letter on
  NonConvert loses that letter, and on JIS the bar's space and a NonConvert
  letter no longer make a thumb SFB: a left thumb SFB cannot happen.
- NonConvert and Convert are rest keys (`thumb_rest_keys`): a thumb rests on
  the one a layout uses. A thumb key's reach is its distance to the nearest
  of its thumb's home key and rest keys, so a rest key costs no travel and
  KanaMode costs its distance from Convert or AltGr (19.05 mm on the Corne).
  The other keys keep their home-key reach.
- A character on a thumb key (a thumb letter, Hands Down Gold's T) takes
  part in the pair and trigram metrics like a finger's key: its pairs with
  the fingers are rolls (the thumb is the order after the index), hand
  changes or alternations, its trigrams rolls, redirects or alternations. A
  thumb's keys lie below every finger's row, so a pair with a thumb is never
  a scissor, a lateral stretch or a row jump.
- The space stays out of them, as it always did: the shared bar, and the
  thumb key a layout types its space on (`board.outOfPairs`, which
  `boardFor` sets per layout; a layout without a space on a thumb key keeps
  the keyboard's own board). Its one exception is the thumb SFB.
- Two consecutive presses of two different keys of one thumb are a **thumb
  SFB**, counted among the bigrams with its travel in `sfb_distance` (the
  thumbs' `same_finger_factor` is 1, as an index's): a letter and the space
  on the same thumb (« e » then space, space then « e »), or two thumb
  letters of one thumb; since the left thumb types on one key, only the
  right thumb's. A trigram with the space stays out of the trigram
  metrics.
- Which thumb presses the space: a layout that types it on a thumb key, that
  key's thumb; the shared bar (`Space`), the thumb the fingering gives it,
  the left one on every board but the Kinesis (the convention since
  2026-11-14, kept). So on JIS a letter on NonConvert beside a space on the
  bar is the left thumb's second key, missing; one on Convert is typed and
  makes no thumb pair. Travel is measured between key centers, as everywhere.
- The optimizer never moves a character onto a thumb key unless its
  `thumbKeys` option names a keyboard that has them
  ([layout-optimizer.md](../../optimizer/docs/layout-optimizer.md)).
- Adding them changed no value of any layout that does not use them, on any
  keyboard (the 649 layouts of the library, eleven keyboards, bit for bit).
  Counting thumb letters' pairs (2026-11-19) changed none either: the 660
  library layouts without a character on a thumb key keep every metric and
  score on both French corpora and the eleven keyboards, bit for bit; of the
  50 with one, 49 moved on the six boards that have thumb keys.

**ErgoDox keys** (maintainer, 2026-11-19: « Complete the model »; the codes,
the Shift keys and the thumb rule decided by the agent, to review by the
maintainer). The `ergodox` board has every key of the ErgoDox EZ (QMK's
`LAYOUT_ergodox_pretty`, 76 positions), coded by the convention of KLA's
ErgoDox QWERTY (`KB.keySet.ergodox.qwerty`), which KLA, KLAnext and Hands
Down's files follow: Minus and Equal on the inner keys of the number row,
Backslash right of P, Backquote, BracketLeft, BracketRight and Quote on the
row below the letters (Backquote under the left index, the three others
under the right middle, ring and pinky). QMK's default keymap puts Equal,
Minus, Quote and Backquote on the outer keys instead; the board followed it
until then, so every layout's ErgoDox values changed with this convention.

- The keys with no KeyboardEvent code take **board-only codes**
  (`board_only_keys` of `analysis_model.json`): `LeftOuterNumber`,
  `LeftOuterTop`, `LeftOuterHome`, `RightOuterNumber`, `RightOuterHome` (the
  pinkies' outer columns), `LeftInnerTop`, `LeftInnerBottom`,
  `RightInnerTop`, `RightInnerBottom` (the index's 1.5-unit inner keys, rows
  2 and 4), `LeftLowerOuter`, `LeftLowerPinky`, `LeftLowerRing`,
  `LeftLowerMiddle`, `RightLowerIndex`, `RightLowerOuter` (the row below the
  letters, by the finger column each sits under), the thumb keys
  `LeftThumbUpperOuter`, `LeftThumbUpperInner`, `LeftThumbMiddle`,
  `LeftThumbLower`, `RightThumbUpperInner`, `RightThumbUpperOuter`,
  `RightThumbMiddle`, `RightThumbOuter` (AltGr's tapped character, below),
  and the Shift keys' tapped characters below.
- They are analysis-only names: never in `physical_keys.json`, the drivers'
  registry, whose every record needs a scan code, an evdev code and a macOS
  keycode, nor on the row-staggered keyboards (the codegen's
  `checkBoardOnlyKeys` refuses either). The registry's F13–F24 would have
  named another key; Tab or CapsLock would give a character key a
  modifier's name. A layout with characters there is measured on the
  ErgoDox; on another keyboard they are on a key it lacks, so unsupported
  (a letter there makes the layout incomplete), as the thumb keys are on ISO.
- **Letters on the Shift keys.** Many files put a letter (q, z, j) on the
  ErgoDox's outer bottom keys, where the board holds Shift. They read as
  QMK's mod-tap does it (`LSFT_T(KC_Q)`): tapped the key types its
  character, held it is Shift. The character takes `LeftOuterBottom` or
  `RightOuterBottom`, at the Shift key's own place and finger; ShiftLeft and
  ShiftRight stay the Shift the engine measures. A held Shift never types
  its own hand's letter (a left-hand character takes ShiftRight), so the two
  uses never meet. The drawings skip the modifiers, so the place shows the
  character. The other boards keep their Shift keys as modifiers only.
- The 4 right board-only thumb keys are also `thumb_keys` (pairs, reach
  from the nearest rest key, the optimizer's `thumbKeys`), present on the
  ErgoDox only. Its 4 left ones (`LeftThumbUpperOuter`,
  `LeftThumbUpperInner`, `LeftThumbMiddle`, `LeftThumbLower`) are
  `idle_thumb_keys` (maintainer, 2026-11-21): the reader still reads a
  file's characters there and the KLA writer writes them back, but
  `keyboard()` leaves them off the board, so they type nothing and are not
  drawn. This moved only Maks Ex, Adextre and Enne P 111 69 on the ErgoDox
  (their characters there are unsupported); every other value of the 783
  layouts on the eleven keyboards and both French corpora is bit for bit
  the same. In a thumb-letter file a thumb key keeps its own code when it is a
  thumb code (67 NonConvert, 74 Convert, 73 KanaMode) or a board-only thumb
  key; the other typed keys of that thumb take its thumb codes left free,
  big keys first, as before. The left 2-unit outer key (66) holds the
  board's Space, and the left thumb types on both 2-unit keys together
  (`left_thumb_typing_keys` of the ErgoDox in `board_geometries.json`;
  maintainer, 2026-11-24), where every other board keeps one: with a
  layout's space or rest key on the inner key (67), the outer one sits where
  the left thumb's second key, Alt (Cmd on macOS), is. A letter there is
  typed by the left thumb and counts in its pairs like a thumb key's
  (`leftThumbKeys`, `layoutBoard`), so KLAnext's Einbinder Orthogonal
  (« u ») and Yp Hina Fu (« e ») are complete on the ErgoDox; they are the
  only library layouts that type on both, and no other value moved. The right 2-unit outer key (75) holds
  AltGr, a modifier. A letter there takes the code the right thumb leaves
  free; when none is left it reads as QMK's mod-tap (`RALT_T`), as the
  Shift keys' letters do (2026-11-25, decided by the agent, to review by the
  maintainer): tapped the key types it, held it is AltGr, on
  `RightThumbOuter`, at AltGr's place and the right thumb, written back at
  75 (`KLA_THUMB_BOARDS.ergodox.modTap`). KLAnext's VCKB and VCKB2 (six right
  thumb letters, d or l there) came in complete on the ErgoDox; no other
  value moved.
- The board names its own outer columns (`outer_keys` in
  `board_geometries.json`: both pinky columns and the two outer keys of the
  row below), which replace the model's `outer_keys` there.
- The reader maps every KLA ErgoDox index to these codes
  (`LAYOUT_FORMATS.KLA_KEYS.ergodox`), and `toKla` writes a layout with a
  board-only or thumb key on the ErgoDox board, each key at its index with
  the board's finger. A thumb key drawing only action signs (⌦ ⇞ ⌘,
  `KLA_ACTION_SIGN`) types nothing and is named unread; KLA's key code 127
  (Delete) and the C1 controls type nothing. A space key whose other levels
  hold a digit (Hands Down XKCD's « ␣ » with « 0 » on AltGr) no longer makes
  a thumb-letter file, and an ErgoDox space-bar index that types no space is
  not read as Space.
- The model change alone left every value on the ten other keyboards
  bit for bit (710 layouts, two French corpora); on the ErgoDox 1376 of its
  1420 rows moved. Reading the 22 library layouts taken from ErgoDox files
  again moved 17 of them; on the other keyboards only Hands Down Extreme
  (its thumb's AltGr « ; » instead of « : »), Enne P 111 69 (its thumb
  symbols on their own upper keys instead of Convert) and Blickensderfer 5
  (its space on the space bar again, complete on ISO) changed.

**Fingering profiles.** `keyboard(id, profile)` and `analyse(…, {profile})`
take a user model of the hand: `{id, name, base: 'standard'|'angle',
fingers: {code: finger}, home: {finger: code}}`. The base fingering and the
model's home keys are the defaults, so an empty profile gives the default
numbers.

- Every metric follows the profile: the finger and hand of each key, the
  distance from each finger's own home key, the rows relative to each
  finger's home row (a staggered index still counts as home), and the
  lateral keys.
- A lateral key is an index key at least 0.75 key toward the center of the
  index's home column, or a pinky key that far outward of the pinky's, on
  the column grid with the stagger removed. On the default boards this rule
  reproduces exactly the list it replaced.
- A home key must be pressed by its own finger, except the space bar, on
  which both thumbs rest (`shared_home_keys`).
- `fingeringProfile(profile)` checks a profile and throws on an unknown base,
  finger or key.

**Shares.** A bigram or trigram metric is a share of the key bigrams or
trigrams **without the space** (a thumb letter's are in), plus the thumb
SFBs with the space ([Thumb keys](#model)); a row metric a share of the non-thumb,
non-modifier presses; finger load a share of every press; a « per character »
metric a share of the typed characters.

## Metrics

| Id                  | Unit  | Better | Definition                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| ------------------- | ----- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sfb`               | %     | lower  | Same-finger bigram: two consecutive keys on one finger, different keys (two keys of one thumb too, the space with a thumb letter of its thumb).                                                                                                                                                                                                                                                                                                                                                           |
| `repeat`            | %     | none   | The same key twice.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `sfs`               | %     | lower  | Same-finger skipgram: first and third key of a trigram on one finger, different keys.                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `sfb_distance`      | mm    | lower  | Same-finger travel: Σ over the SFBs of n × the distance between the two keys' centers (mm, the `distance` metric's geometry) × the finger's `same_finger_factor` (pinky 1.7, ring 1.3, middle and index 1), per 100 key bigrams, plus 0.5 × the same sum over the SFS (first to third key) per 100 key trigrams. genkey's finger speed, Oxeylyzer's SFB × distance / finger weight and the Keyboard Layout Optimizer's `finger_repeats`; the finger factors are Cyanophage's. Weight 0.26 beside `sfb` 5. |
| `lsb`               | %     | lower  | Lateral stretch bigram: one hand, adjacent fingers, one key lateral (index inner column Digit5/T/G/B, Digit6/Y/H/N; pinky outer keys Backquote, IntlBackslash, Minus, Equal, brackets, Quote, Backslash).                                                                                                                                                                                                                                                                                                 |
| `scissors`          | %     | lower  | Full scissor: one hand, adjacent fingers, the longer finger two or more rows below the shorter one (lengths: middle > ring > index > pinky).                                                                                                                                                                                                                                                                                                                                                              |
| `half_scissors`     | %     | lower  | Half scissor: the same, one row apart.                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `pinky_ring`        | %     | lower  | Pinky–ring pair: one hand, the pinky and the ring finger, any rows (the same row included; Oxeylyzer's `pinky_ring_bigrams`; Cyanophage's pinky–ring scissor is its part on different rows). A half scissor between them is counted in both. Weight 0.14 beside `sfb` 5 (maintainer, 2026-11-24).                                                                                                                                                                                                         |
| `row_jump`          | %     | lower  | Row jump, the maintainer's « skipgram »: two consecutive keys typed by two different fingers of one hand on different logical rows; one finger's move is an SFB, counted there (maintainer, 2026-11-21). A scissor is one too. Graded by its fingers times its rows ([Graded costs](#graded-costs)).                                                                                                                                                                                                      |
| `hand_run`          | %     | lower  | Same-hand runs: 100 × (the mean, over the keystrokes, of the multiplier of the same-hand run each is in − 1), by the run scale of `grades.hand_run`; the space and the thumbs end a run, read from the key bigrams and trigrams as a chain ([Graded costs](#graded-costs)).                                                                                                                                                                                                                               |
| `roll_in`           | %     | higher | Two-key inward roll: one hand, different fingers, toward the index.                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `roll_out`          | %     | higher | Two-key outward roll: toward the pinky.                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `hand_change`       | %     | none   | Two keys on different hands.                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `roll3_in`          | %     | higher | Three-key inward roll: one hand, no repeated finger, the order rising on both moves.                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `roll3_out`         | %     | higher | Three-key outward roll: falling on both moves.                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `alternation`       | %     | higher | Trigram whose hand changes on both moves (left-right-left); its first and third keys may share a finger (cmini and Oxeylyzer print those apart as an SFS alternation).                                                                                                                                                                                                                                                                                                                                    |
| `redirect`          | %     | lower  | One hand, no repeated consecutive finger, the direction changes.                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `redirect_bad`      | %     | lower  | A redirect without the index (counted in `redirect` too).                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `home_row`          | %     | higher | Presses on the home row.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `top_row`           | %     | none   | Presses on the top row.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `bottom_row`        | %     | none   | Presses on the bottom row.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `number_row`        | %     | none   | Presses on the number row.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `distance`          | mm    | lower  | Mean distance per typed character from each pressed key's finger home key to the key (modifiers included), with 19.05 mm per key unit; a wide modifier is pressed at its end nearest the hand.                                                                                                                                                                                                                                                                                                            |
| `finger_imbalance`  | %     | lower  | Half the sum over the eight fingers of the gap between their share of the non-thumb presses and the ideal load (`ideal_finger_load`).                                                                                                                                                                                                                                                                                                                                                                     |
| `hand_imbalance`    | %     | lower  | Gap between the left and right hands' shares of the non-thumb presses.                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `pinky_load`        | %     | lower  | Both pinkies' share of the non-thumb presses.                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `modifier_usage`    | %     | lower  | Characters typed with Shift or AltGr held.                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `altgr_usage`       | %     | lower  | Characters typed with AltGr held (its layer; counted in `modifier_usage` too).                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `dead_key_usage`    | %     | lower  | Characters typed through a dead key.                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `context_key_usage` | %     | none   | Characters typed by the layout's own repeat or magic key ([magic and repeat keys](../../../layout/format/docs/magic-and-repeat-keys.md)); shown, not scored.                                                                                                                                                                                                                                                                                                                                              |
| `outer_column`      | %     | lower  | Non-thumb presses on the 7th right-hand column (Equal, BracketRight, Backslash).                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `unsupported`       | %     | lower  | Characters of the corpus the layout cannot type.                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `compact_fit`       | %     | higher | Mean, weighted by the form factors' weights, of the share of the corpus's characters still typed on each compact form factor (`form_factors`: the missing keys of each). A form factor marked `per_keyboard_format` (ISO and ANSI 60–100 %) is measured on the chosen keyboard format (`keyboard_formats`: 100 %, TKL, 75 %, 65 %, 60 %, the editor's and the Comparer's « Format »), each lacking the `keyboard_blocks` it hides; with no format chosen, its weight is shared equally over the formats.  |
| `char_coverage`     | %     | higher | Share of `reference_characters` the layout types, substitutes excluded.                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `direct_digits`     | %     | higher | Ten points per digit on the base layer.                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `shortcut_left`     | %     | higher | Σ usefulness × ease of the key of each shortcut letter (`shortcut_letters`, `shortcut_key_ease`; 0 on the right hand) over Σ usefulness. The Command layer wins over the base.                                                                                                                                                                                                                                                                                                                            |
| `distinct_chars`    | chars | none   | Distinct characters the layout types by any way (see [Coverage and simplicity bonuses](#coverage-and-simplicity-bonuses)).                                                                                                                                                                                                                                                                                                                                                                                |
| `coverage_bonus`    | %     | higher | `distinct_chars` over the fixed cap `coverage_cap` (1,000), at most 100 %.                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `simplicity`        | %     | higher | Mean of the objective simplicity rules (accents on their base letter's key, paired signs side by side, digits in order).                                                                                                                                                                                                                                                                                                                                                                                  |

## Global score

`contribution(m) = sign(m) × weight(m) × value(m)`, with `sign = +1` when higher
is better and `−1` when lower is better; `total = Σ contributions`. A penalty
metric (lower is better) counts only its part above its floor:
`value(m) = max(0, metric − floor(m))` (Cyanophage's optimizer, so tiny
differences between good layouts do not decide the rank). The floors are
`floors` in `score_weights.json`, all 0 (the whole value) by default;
`analyse()`, `scoreSession()`, `score()`, `rescore()` and `keyScoreCost()`
take `floors` (metric → floor, the defaults for the others), and a key's cost
is its share of the part above the floor. The pair matrix and the word
efforts give per-unit points without floors (a floor belongs to a whole
text's share), and the ways of typing choose by the default weights alone. Every weight
is a finite number ≥ 0, in points per percentage point (or per millimeter).
The defaults and their justification are in the study, section « Default
weights »; the maintainer set `sfb` 5 with `sfb_distance` 0.26 (a 1 u SFB
keeps costing about 10, 5 + 0.26 × 19.05 mm, and a longer one more), `altgr_usage` 5 and `dead_key_usage` 3
on 2026-11-19. A weight of 0 removes a metric from the score; the Studio shows each
contribution beside the metric. The graded metrics weigh their graded value
([Graded costs](#graded-costs)); a floor applies to that value.

### Graded costs

The maintainer's decisions of 2026-11-21 (docs/memory/maintainer-decisions.md):
single weights become scales. `score_weights.json` « grades » gives each a
table, each factor multiplying the metric's weight for one kind of its events,
so the weight stays the base and its grades the scale:

- `sfb` by the rows its finger crosses: `same_row` (an index's or pinky's
  lateral move, a thumb's two keys), `one_row` (home to top), `two_rows` (two
  or more: bottom to top). A two-row SFB is worse than a one-row one.
- `row_jump`, the maintainer's « skipgram »: a same-hand bigram on two
  different fingers whose keys are on different rows. One metric for every
  row distance, graded on two axes whose product weighs each pair: its
  fingers (`adjacent`, `one_apart`: a finger between them, `index_pinky`:
  barely counted) and its rows (`one_row`, `two_rows`: two or more). One
  finger's move is an SFB, never a row jump, so nothing is counted twice;
  the same row on two fingers is neither. This one metric replaces the
  earlier pair « skipgram on one row, `row_jump` on two or more »: one weight
  (half of `sfb`'s) and one table keep the maintainer's order (SFB 2 rows >
  SFB 1 row > adjacent fingers > one apart > index and pinky, pinned by
  `test-layout-analysis-engine.cjs`, section 16b) without a second metric to
  keep apart from the first. A scissor (adjacent fingers, the longer one
  lower) is a row jump too, priced on top by `scissors` or `half_scissors`.
  The same-finger skipgram `sfs` (first and third key of a trigram) keeps its
  single weight.
- `distance` by the finger that travels: `pinky`, `ring`, `middle`, `index`,
  `thumb`; a key's move costs less with the index than with the pinky.
- `alternation.rewarded` (a switch): whether the `alternation` weight rewards
  the trigrams whose hand changes on every key at all; off, they earn
  nothing whatever the weight.
- `hand_run` (a run scale): the multiplier of a keystroke by the length of
  the same-hand run it is in, `length_1` (a perfect alternation, 1) to
  `length_6`, then `length_6` plus `growth` per key beyond (by default 1, 1,
  2, 3, 4, 5 and growth 1: three keys weigh 2, four 3, and so on). The
  `hand_run` metric is 100 × (the mean multiplier over the keystrokes − 1),
  in %: 0 when the hands alternate on every key. A run is counted over the
  key stream, not over words: the space and the thumb keys end it. The
  corpus tables hold no n-gram longer than three characters, so a run's
  length is read as a second-order chain from the key bigrams and trigrams
  (the chance a run starts, the chance it carries on), the scale summed up
  to its last length and its linear growth in closed form; a run that always
  carries on is as long as the stream. « vacances » on Ergo-L, typed by the
  left hand alone, weighs hundreds of % where Ergopti's alternation weighs
  0 (the engine test). hand_run is a property of the whole stream, so the
  keys' costs, the word efforts and the ways of typing leave it out (as the
  finger loads).

`analyse()` returns `parts`: each counted cell's share of its metric's whole
(% of the key bigrams; a row jump's cells are named « <fingers>\_<rows> »),
each finger type's part of the travel (mm per character, adding up to
`distance`) and a same-hand run's chances (`hand_run`: start, carry,
keystrokes); `score()` weighs `Σ factor × part`, so a grade edited in the
Comparer re-scores without analyzing, and `rescore()` shows `hand_run` again
by its scale. With every factor at 1, the alternation rewarded and the
`row_jump` and `hand_run` weights at 0 (`flatGrades()`), the score is the
single weights' one to the last bit (pinned by
`test-layout-analysis-engine.cjs`, section 16b). The ways of typing choose by
the default grades, as by the default weights. The Comparer edits every grade
in its metric's weight card (« Réglages du score »: a number per factor or
multiplier, a checkbox for the switch, each checked by `scoreGrades`), and its
settings file carries them. The proposed scale, its grounding in the other
analyzers and its ranking impact on the library are in
[the graded costs report](layout-analysers/graded-costs-ranking.md).

### Mark

The maintainer's decision of 2026-11-24 (docs/memory/maintainer-decisions.md),
after Alt Alpha Ranker: the score's points read as nothing, so every layout
gets a **mark**, an index on QWERTY on the same corpus, board and settings.
A layout's cost is minus its total (its penalties less its rewards, in
points), and

    mark = 100 × (2 − cost / cost(QWERTY))   (markIndex)

QWERTY reads 100 on every corpus, a layout costing 23 % less than QWERTY
reads 123, one costing nothing 200, a net reward above 200, with no ceiling;
one costing twice QWERTY's cost reads 0, and a worse one below 0. QWERTY
never changes, so a mark is reproducible and independent of the library.
`score()` reads QWERTY's total from `result.referenceBasis`, its measures on
the same table and options (`analyse()` measures QWERTY once per table and
options, cached), so `rescore()` follows new weights, floors and grades.

**Why linear, not the ratio cost(QWERTY) / cost(layout).** The rewards
nearly offset the penalties of a good layout: on Don Quichotte with the
default settings QWERTY costs 181.16 points and Ergopti+ 7.37, Erglace 4.62
on Swann, and no library layout reaches a cost of 0 on Nemolivier, Swann,
the English Wikipedia articles or Pride and Prejudice. The ratio would read
Ergopti+ about 2,460 and an optimized layout near a cost of 0 tens of
thousands, and it has no value at a cost of 0, which the optimizer can pass.
The index above keeps QWERTY at 100 and « 23 % better » at 123 while staying
linear in the total: it ranks the layouts exactly as their totals do (pinned
on both golden corpora, `test-layout-analysis-engine.cjs`, section 9), its
differences are points scaled by one number (one mark is 1 % of QWERTY's
cost), and every layout has one. On Don Quichotte Ergopti+ marks 195.93.

**QWERTY's cost at or below 0.** The index needs QWERTY to cost points: on a
toy text (« asdf » on the home row) or with settings that reward more than
they penalize (every weight at 0, rewards alone), QWERTY's total is at or
above 0 and `markIndex` refuses it as `mark_reference_cost` with the cost;
`analyse()` refuses the analysis, and the Comparer and the Optimizer say so
in words (`layout_analysis.error.mark_reference_cost`), the results left as
they were. QWERTY costs points on every built-in corpus with the default
settings (pinned on each, section 9). `measure()` gives the measures alone
on any text.

## Ways of typing

A layout may type a character in several ways: « . » on two keys, « é » on
its own key, through AltGr and behind a dead key, « où » with one AltGr chord
or two taps. The engine types each occurrence the way a typist would: the one
that costs least where it stands (maintainer, 2026-11-16).

**Ways.** `compileWays` lists every way of each character, best first by the
out-of-context order (fewer presses and held modifiers, then fewer AltGr
presses, fewer keys, lower key indexes, fewer Shift presses, the same order as
before). Two ways on the same keys keep the cheaper one, which no context can
reverse; at most four are kept (`MAX_WAYS`; the library never has more). A
dead key closed by a thumb key (the space bar on any level) types the dead
key's own sign: it stays the way of a character that has no other, and the
fixed path keeps it, but it is never a context alternative. The pair metrics
leave the space out, so such a way would hide an SFB behind an extra press no
typist makes.

**Cost.** The choice minimizes the score points the keystroke metrics take,
by the default weights `w` (`score_weights.json`; not the user's, so a way of
typing does not follow the ranking weights and `rescore` stays exact), except
the three **access weights** `a` (`ACCESS_WEIGHTS`), which are the user's
(below). For a corpus of `N` characters, `B` bigrams and `T` trigrams,
typing one occurrence costs `cost / N` points with:

- each press of key `k`, held modifiers included:
  `w.distance × reach(k) + 100 × (w.pinky_load [pinky] + w.outer_column [outer
column] − w.home_row [home row, not a modifier])`, thumbs carrying only their
  distance;
- per character: `100 × a.modifier_usage` if a modifier is held,
  `100 × a.altgr_usage` more if AltGr is held, `100 × a.dead_key_usage`
  behind a dead key (times the characters of a multi-character output);
- each key pair, times `N / B`: `100 × (w.sfb [SFB] + w.scissors [full] +
w.half_scissors [half] + w.lsb [lateral] − w.roll_in [inward] − w.roll_out
[outward])`, the classification of the `sfb` … `roll_out` metrics;
- each key triple, times `N / T`: `100 × (w.sfs + w.redirect + w.redirect_bad −
w.roll3_in − w.roll3_out − w.alternation)` by the same classification.

`finger_imbalance` and `hand_imbalance` are not sums over keystrokes and take
no part. `result.typing.cost` is that sum over the path typed, in points.

**Access weights** (maintainer, 2026-11-19). How a character is reached is
costed by three weights of the score, which the user edits with the others
in the Comparer's « Réglages du score »:

| Weight           | Default | Per character typed this way                                                    |
| ---------------- | ------: | ------------------------------------------------------------------------------- |
| `modifier_usage` |     0.5 | Shift or AltGr held.                                                            |
| `altgr_usage`    |       5 | AltGr held: the cost of the AltGr layer, added to `modifier_usage`.             |
| `dead_key_usage` |       3 | Typed through a dead key: the cost of the sequence's extra press, per sequence. |

The positions are costed by the per-press weights above (`distance`,
`pinky_load`, `outer_column`, `home_row`), the dead key's own press
included, and its pairs by the pair weights (an SFB from the letter before to
the dead key, Ergo-L's « ié »). By default, per character and in points per
percentage point: an AltGr chord costs 5.5 plus the AltGr thumb's reach; a
dead key 3 plus its press (its reach, a pinky or outer-column key, its pairs),
so less than AltGr; a direct key off the center about 1 to 1.7 (outer column
1, pinky 0.3, its reach); an SFB 5 plus 0.26 per millimeter of its travel
(`sfb_distance`: 10.1 for E to D, 1 u down, and 23.0 for a pinky's Q to Z).
So a direct key, even off the center, beats a dead key, a dead key beats
AltGr, and both beat an SFB. The user decides otherwise by these weights: `altgr_usage` below `dead_key_usage` prefers AltGr, a larger
`dead_key_usage` prefers an off-center key. A chained dead key pays
`dead_key_usage` once and its further presses through their positions and
pairs.

They are the user's in the choice, unlike the other weights, because they
state how the user types rather than how a layout is ranked. An edit of one
therefore types the layouts again: the Comparer analyzes again instead of
re-scoring, `rescore` refuses results chosen by other access weights, and
`scoreSession` (the optimizer) plans by the same weights as `analyse()`, so
its objective stays exact. The other analyzers' scorers (`keyNgrams`) type by
the default access weights.

Measured on the Nemolivier anthology (ISO): Ergo-L's SFB is 1.79 % typed the
fixed way and 0.97 % typed the best way, which reaches 26 characters by a
second way (é through Shift+AltGr and its acute dead key, è through its grave
one, `'` through AltGr). With the default weights (`sfb` 5 and its travel,
`altgr_usage` 5, `dead_key_usage` 3) it is 0.97 %, 0.77 % of the characters
typed another way; at `altgr_usage` 0 and 2 still 0.97 %, at 10 1.26 % and at
20 1.66 %. Under the former defaults (`sfb` 10 flat, `altgr_usage` 2) it was
1.52 % at 10 and 1.78 % at 20: the SFB's travel keeps the detours that avoid
a long SFB.

**Choice.** For a character `b` with several ways between `a` and `c`, the
engine picks the way `v` of least

```text
own(v) + across(wa, v) + across(v, wc) + triple(wa, v, wc)
       + Σz P(z | a, b) × triple(wz, wa, v) + Σd P(d | b, c) × triple(v, wc, wd)
```

where `wa`, `wc`, `wz`, `wd` are the neighbors' cheapest ways, `across` the key
pair and triples between two ways (the walk's own step), and
`P(z | a, b) = tri(z, a, b) / bi(a, b)`. At a segment edge the missing side is
left out; a tie keeps the earlier way, so a layout with one way per
character, or whose cheapest way always wins, is typed exactly as before.

**Multi-character outputs.** A two-character output (a cell or a dead-key
rule typing « où ») replaces the two taps of its bigram when its own cost is
less than the taps' (their own costs and the pair between them). Outputs that
would overlap (one ending in the character the other starts with) keep the
one that saves the most; an output repeating its character is not used.
Each chosen output becomes one token of the tables (`tokenTable`); longer
outputs count in `distinct_chars` only.

**Tables, not text.** The corpus is known by its n-gram counts only (the
keystats store holds no text), so the choice is a function of each
character's trigram context, and the walk splits each n-gram over the ways
used. An occurrence's way is read from the trigram it is the middle of (its
bigram at a segment edge), which the tables count exactly. A statistic that
needs a fourth character (a pair of two characters that both have several
ways, a triple whose first or last character has several ways) completes the
trigram table as a second-order Markov chain (each side's share of ways,
independent given the pair or triple). On « Du côté de chez Swann » and the
Nemolivier anthology this moves SFS by at most 0.04 points and alternation by
0.01 against typing the text itself; the gate holds the tables to the text's
own stream, exactly except for those n-grams.

**Repeat and magic keys** (maintainer, 2026-11-25;
[magic-and-repeat-keys.md](../../../layout/format/docs/magic-and-repeat-keys.md)). A layout's `context`
puts on a key's level a repeat key (`{repeat: 1}`, the last character typed;
`{repeat: 2}`, the one before it) or a magic key (`{magic: id}`: the rule of
`magic[id].rules` whose `after`, one or two characters, is the longest end of
the text typed, else the table's `fallback`; each output is a text of one to
`context_keys.types_max` characters, maintainer 2026-11-26).
The context is the output text, never the keys pressed, and
`contextOutput(action, magic, before)` is its one definition, replayed by
`common/tests/corpus/layouts/magic_vectors.json`. `layoutFromRows` keeps the
records beside the rows (every reader of the rows reads characters only) and
refuses an unknown table, a rule without context or with a longer
one, a context twice, an output of no character or of more than `types_max`,
and a level that also types its cell; a table no key names is kept, inert (a
table is independent of the keys, maintainer 2026-11-26). A rule or fallback
that types a text of several characters is **counted** (maintainer, 2026-11-26:
a press that types N characters is a large saving): `textTokenTable` turns the
text, after the rule's context, into one token (`text` CONTEXT_SEP `t<index>`)
that only the magic key types, and the characters, pairs and triples of the
text leave the counts as the token enters them (`textRuleTable` is the
inspection door). A context and text of up to three characters are the
table's own counts; longer ones and the neighbors beside them are estimated as a
second-order Markov chain (P(c | a, b) = tri(a, b, c) / bi(a, b)), as
`tokenTable` does for a fourth character, so a corpus where a character does
not follow its two before it gets an estimate, not a count. A fallback text
counts where no other rule of its table has its context. The golden tests
(`test-layout-context-keys.cjs`, « text rules ») compare the table with the
corpus's own counts after replacing the text by a character, exactly on a
deterministic corpus, and the metrics of a layout whose key types a text with
those of a layout whose key types that character. Such a token is taken
wherever its text follows its context (it saves presses, which the points, shares
of the corpus's characters with the home row and the rolls rewarded, do not
weigh), unlike the characters a key types as an alternative, which the best
plan keeps only when its whole path costs less. Limits: the trace and « typed via »
show the characters of the text on their own keys; `context_key_usage`
counts a text's press once; a text a corpus never holds changes nothing; rules
whose texts overlap in the corpus are counted each, then clamped at zero.
Measured on 2,000,000 characters of Swann with ten text rules: the first analysis takes about 30 ms more
(142 ms against 112 ms), and the table is cached per table and rules. `contextWays` makes each such key on each level the board
presses a one-key way marked `context: 'repeat' | 'magic'`; it is no way of a
character in `compileWays`, being one only after its context. The best typing
(never the fixed one) splits the token table (`contextTable`): a character
that such keys type after the characters before it becomes a context token
whose ways are its own (its cheapest out of context first) then the keys';
the characters before a pair's first token and a triple's first two are read
from the triples, so the tables keep every count. The choice then weighs
those ways like any other. It weighs each with its neighbors typed their
cheapest way out of context, so two such ways in a row can meet on one finger
unforeseen: the plan keeps the context tokens only when its whole path
(`typing.cost`) costs less than the plan without them. The repeat or magic
key's press counts in every metric like any key's; `context_key_usage` gives
their share of the characters (shown, not scored), the typing paths
(`kind: 'repeat' | 'magic'`), the trace and the word efforts show which
characters took them, and the boards and « typed via » show the key by its
label (`context_keys.labels`: ↻, ↻², ◆; never ★, the Ergopti+ hotstring
trigger). The optimizer's `scoreSession` compiles, plans and walks such a
layout whole at every trial.

**Guarantee.** Where the characters with several ways stand at least three
places apart, the best path costs no more than the fixed one (the gate's
seeded property test); across the library on the two French corpora it never
does either. The global score may still move the other way by a fraction of
a point, through `finger_imbalance`, which the choice does not see.

## Coverage and simplicity bonuses

Two small bonuses, scored apart from the effort metrics (maintainer,
2026-11-16).

**Coverage.** `distinct_chars` is the number of distinct characters the
layout types by any way (any level, dead keys, the characters of
multi-character outputs; substitutes excluded), shown but not scored.
`coverage_bonus = 100 × min(distinct_chars, coverage_cap) / coverage_cap`,
with the fixed cap `coverage_cap = 1000` (`analysis_model.json`): a fixed cap,
not the best of the layouts compared, so a layout's value never depends on the
others and the optimizer's objective stays stable; 1,000 is past every
layout but bépo (1,771) and Ergo-L (557), Ergopti 480, AZERTY 129, QWERTY 95.
Its weight, 0.05, makes the whole bonus worth 5 points, less than one point
of SFB (5 flat and 0.26 per millimeter of travel, at least 9.95 for a one-key
move): the gate checks that a toy layout of 1,094 characters with
SFBs ranks below one of 2 characters without. The older `char_coverage` (share
of `reference_characters`) is unchanged.

**Simplicity.** The mean of the rules that have something to measure, each
from 0 to 100 % (`result.simplicity`):

- `accents`: of the accented Latin letters (a letter A–Z with combining marks
  once decomposed) typed only through AltGr or a dead key, the share whose
  last key is the base letter's own key (dead key then e for ê, AltGr+e for
  é). Letters on a key of their own are not measured: they need no mnemonic.
- `pairs`: each pair of `simplicity_pairs` (`() [] {} <> « » “ ” ‘ ’`) the layout
  types: 1 when the closing sign is on the key right of the opening one, on
  the same level; ½ when it is left of it, or both share one key with the
  opening one on the lower level; 0 otherwise.
- `digits`: of the steps 1→2 … 8→9, 9→0, the share where the next digit is on
  the key right of the previous one, on the same level.

« The key right of » is the next key of the same row (a split board's other
half included); every way of each character is tried. Weight 0.03: at most 3
points. Left out as not objective enough: a shifted sign « related » to its
base sign (no rule says which relations count), « consistent layer logic
across letters » (no definition that does not encode one layout's design),
and « few distinct mechanisms » (counting mechanisms penalizes a dead key that
adds characters, against the coverage bonus, and has no sourced scale).

## Credits

Every library layout names its authors (`authors`, with `year`, `url` and
`licence` when known) or, failing that, the collection it was taken from
(`source`). A registry layout takes them from its `meta.toml`; the others from
`packages/analysis/analyzer/catalog/common/layout_credits.json`, whose `basis` says whether
the author's own page, file or repository states the credit (`source`, with
`checked`, the date it was read, and `evidence`, what it says) or it is the
generally known author still to be checked (`knowledge`); a KLA layout's
credit is the author its file names (`collection`: KLA's « author » field,
which can be the person who submitted the layout). The « Comparer »
shows the credit and the link in each layout's details.

## Other analyzers' scores

`packages/analysis/analyzer/src/common/analyser_scores.js` (global `LAYOUT_ANALYSER_SCORES`,
loaded after the engine) gives each layout's score as KLA, its SteveP fork,
KLAnext, a200, carpalx, keygen, genkey, Oxeylyzer, Keyboard Layout Optimizer,
the Cyanophage optimizer, keycraft, cmini and the Ergo-L analyzer compute it,
on the same cached tables; its
formulas, sources, licenses and fidelity are in
[analyser-scores.md](analyser-scores.md). The engine's `keyNgrams(layout,
ngrams, {keyboard})` exposes the expanded key stream `analyse` measures
(presses, key bigrams and trigrams as sparse counts), cached per prepared
table, layout object and keyboard.

## Built-in corpora

`packages/analysis/corpus/catalog/common/register.json` is the license register of every text under
`packages/analysis/corpus/catalog/languages/<language>/original` and `packages/analysis/corpus/catalog/common/code`. For each text it records what it is, its source, its
license, the attribution it requires, a status and the evidence. The status is
`ship`, `hold` (waits for the maintainer) or `refused`.

`packages/analysis/analyzer/catalog/common/corpora.json` lists the built-in corpora by
file. Their license, attribution and source are read from the register, so the
register is the one source for them. The codegen enforces three rules:

- it refuses a text with no register entry;
- it refuses an entry with no text;
- it refuses a built-in corpus whose status is not `ship`.

The codegen counts the n-grams of each built-in corpus with the engine's own
`ngramsFromText` and writes only the tables (with their `breaks` and the
analyzers' own counts, `analysers`, for a text; a word list or a count table
has none). Each corpus gets its own file,
`_generated/corpus_<id>.js`, loaded when the corpus is chosen, with the
license and attribution in its header. `LAYOUT_ANALYSIS_DATA.corpora` lists
the corpora with their license, attribution, source and size, and the page
shows them under the corpus picker. Each entry of `corpora.json` also says
what sort of text it is (`kind`: `literature`, `encyclopedia`, `news`,
`sentences`, `words` for a word list or word frequencies, `code`), which the
Comparer's picker names on each entry under its `language` group; the codegen
refuses another kind, and a `code` corpus is the only one whose language is
`code`. The library's collections (`layout_library.json` `sources`) each carry
the `name` the Comparer's origin filter shows, which the codegen requires.

Shipped as of 2026-11-14:

- _Don Quichotte_ (Furne), _Du côté de chez Swann_, _Don Quixote_ (Ormsby)
  and the Nemolivier anthology: public domain.
- _Autonomie_: CC BY-SA 1.0, re-imported from its ISO-8859-1 original.
- The Hello World programs, with and without letters: MIT.
- The Leipzig French news and Wikipédia samples: CC BY 4.0, by the
  maintainer's choice. `strip_sentence_numbers` removes their line numbers.
- Subtitle word frequencies in French, English, German, Spanish and Italian
  (Hermit Dave's FrequencyWords, from OpenSubtitles2018): CC BY-SA 4.0. Their
  `format` is `word_frequencies`: each « word count » line is counted with a
  space on either side, so their n-grams stay inside words and at word
  boundaries. The page says so under the corpus picker.
- Code: JavaScript (lodash 4.17.21), Python (four modules of rich 13.7.1) and
  Rust (three files of ripgrep 14.1.0), all MIT, each with its license text at
  the top of the file.

- Project Gutenberg books, without its header and license footer: _Les
  Misérables_ I (Hugo), _Germinal_ (Zola), _Le Tour du monde en
  quatre-vingts jours_ (Verne), _Madame Bovary_ (Flaubert), _Pride and
  Prejudice_ (Austen), _Alice's Adventures in Wonderland_ (Carroll) and _The
  Adventures of Sherlock Holmes_ (Conan Doyle); in German
  _Effi Briest_ (Fontane) and _Die Verwandlung_ (Kafka), in Spanish _Don
  Quijote_ (Cervantes) and _Marianela_ (Pérez Galdós), in Italian _Le avventure
  di Pinocchio_ (Collodi) and _Ricordi d'infanzia e di scuola_ (De Amicis), all
  in the public domain. `tools/build/import-corpus-texts.cjs` rebuilds each from
  the ebook pinned by SHA-256 in `packages/analysis/corpus/catalog/common/text_sources.json`, with one
  stripping rule (the work between the START and END markers, LF line ends,
  blank edges and a closing « End of Project Gutenberg » line removed,
  indentation kept), which reproduces the French and English books byte for
  byte. Each register note records why the book is in the public domain in
  the United States (published before 1931) and in the European Union and
  France (author dead more than 70 years).
- French Wikisource works Project Gutenberg's corpora lack, shipped under
  CC BY-SA 4.0 by the maintainer's choice (2026-11-21), « Wikisource
  contributors » credited: _Maria Chapdelaine_ (Hémon), _Poil de Carotte_
  (Renard) and _Bubu de Montparnasse_ (Charles-Louis Philippe). The same
  importer reads the page revisions listed in `wikisource_texts` (MediaWiki
  `action=parse&oldid`, one request per 1.5 s) and keeps only their
  paragraphs (`wikisourceText`: no header, navigation, caption, footnote,
  style or hidden verse indent). The parser's HTML carries render ids, so the
  pin is the SHA-256 of the text written, and the register note names each
  page read as « <title> (revision <revid>) ». The importer refuses a work
  (`wikisourceRefusal`, tested by `tools/test/test-corpus-text-sources.cjs`)
  unless its register entry is CC BY-SA 4.0 and credits « Wikisource
  contributors », its `gutenberg_absent` records when and how Project
  Gutenberg was found to lack it, and its `public_domain` years were free in
  the year of that check: first published more than 95 years before (United
  States) and its author dead more than 70 years before (European Union).
- Tatoeba: the first 30,000 French and English sentences of the « detailed »
  exports, CC BY 2.0 FR. Each line keeps its sentence id and author, as the
  license asks. Their `format` is `tsv`, and `tsv_text_column` picks the
  sentence.

- Count tables (`format` `count_table`, « ergopti-count-table » version 2),
  from the Leipzig Corpora Collection (shipped under CC BY 4.0 by the
  maintainer's choice, Ergopti being non-commercial): a million sentences each
  of Wikipedia (French 2021, English 2016, German, Spanish and Italian 2021)
  and of news (French, English, German, Spanish and Italian 2024),
  counted as text, so bigrams and trigrams cross words; and Lexique 4.10's
  word forms weighted by their frequency per million (CC BY-SA 4.0), counted
  by the word-list rule, so their n-grams stay inside words and the page
  shows the word-list caveat. A table holds `chars`, `bigrams` and `trigrams`
  with their counts, how it was counted (`counted_as`: `text` or
  `word_list`), the count each table kept from (`pruned_below`) and what that
  pruning changed (`prune_check`), and its word table (`words`: the engine's
  `WORD_TABLE_SIZE`, 1,000, most frequent words of the same sentences or
  list, by its word rule `countWords`, most frequent first); the reader
  refuses another format or version, an n-gram of the wrong length, a count
  under its floor, or a word table that is empty, longer than 1,000, unsorted
  or holds anything but lower-case words of two letters or more. Their
  titles describe rather than name a work, so each has a localized name
  (`title_key`, `layout_analysis.corpus.name.<id>`, in the 21 locales) that
  the Comparer, the analysis panel and the Optimizer show. Each table is
  0.3 to 0.8 MB of JSON, and its generated `corpus_<id>.js` is loaded only
  when its corpus is chosen.
  `tools/build/import-count-tables.cjs` rebuilds them from the archives pinned
  by SHA-256 in `packages/analysis/corpus/catalog/common/count_table_sources.json` (a tar.gz is read
  in Node: Git for Windows' tar takes « C:\ » for a remote host), with the
  engine's own counting rules. It first repairs the UTF-8 a crawled page decoded as
  CP1252 (the French news sentences hold some 2,600 such apostrophes), so one
  apostrophe is not counted as three rare characters. It drops the n-grams rarer than the register's
  `prune_ratio` of their table (5e-8) and refuses a table when any metric of
  QWERTY, AZERTY, BÉPO, Ergopti, Dvorak, Colemak or Ergo-L measured on the
  pruned counts differs from the full counts by more than 0.05 (percentage
  points for shares, and for `sfb_distance` in the points of the same-finger
  shares it weighs: its change divided by its mean travel); the largest
  change, recorded in `prune_check`, is 0.037. Leipzig offers no larger
  download than a million sentences for these corpora, and the tables are
  bounded by their pruning, not by the corpus size.
- Imported by the maintainer's choice (2026-11-21): every sentence of
  Tatoeba's French, English, German, Spanish and Italian exports
  (`tatoeba_sentences`, CC BY 2.0 FR, « Tatoeba contributors » credited with a
  link to the export naming each author; bzip2 unpacked by the `bzip2`
  program, as Node has no codec), counted as text; Peter Norvig's
  `count_1w.txt` (`word_counts`, 333,333 English Web words, no data license
  stated, derived from Google's Web 1T, shipped with that credit), counted by
  the word-list rule; and the chat corpus, Taskmaster-1's 7,708 written
  dialogs (`taskmaster_dialogs`, CC BY 4.0, Google), each utterance one line
  of text. Tatoeba rewrites its exports weekly: keep the archives
  (`--archive-dir`) to rebuild those tables.
- Google Books Ngram (version 20200217, CC BY 3.0): the French, English,
  German, Spanish and Italian 1-grams, counted by the word-list rule
  (`google_books_1grams`). The shards (6, 24, 8, 3 and 2: 3.2, 6.4, 6.2, 1.9
  and 2.3 GB) are streamed through curl and gunzip, never stored, each hashed as
  it streams and refused unless its SHA-256 is its pin (`--record-pins` writes
  the first hashes); a shard cut by a reset connection is counted again, up
  to three times. A token weighs its matches from 1950 to 2019, if at least
  `min_count` (100); tagged copies (« livre_NOUN ») and tokens with digits or
  signs are left out, capitals are kept. Shards add up by own keys: a token
  such as « constructor » is a word, not an `Object` member. Portuguese and
  Dutch wait for a library layout and an Optimizer label (TODO.md, « More
  Leipzig languages »).

`packages/analysis/corpus/catalog/languages/<language>/frequency/` holds the downloaded frequency lists and count
tables, which the register covers like the texts.

Each word table is counted from the same shipped text as its n-grams (the
sentence column of a Tatoeba export, the « word count » lines of a frequency
list, each word as often as the list says), so it carries the same license and
attribution, written in the generated file's header; a count table's word
table comes from the same archive as its n-grams. `LAYOUT_ANALYSIS_DATA.corpora[].words`
gives how many words each corpus keeps.

The study (`packages/analysis/analyzer/docs/layout-analysers/report.md`, section 18) lists what
is refused, and why.

## Layout file formats

`packages/analysis/analyzer/src/common/layout_formats.js` (global `LAYOUT_FORMATS`) reads a
layout file into the engine's shape and reports, item by item, what it could not
map (`{format, layout, unmapped: [{what, detail}]}`); a file it cannot read at
all is refused with a stable code (`format_unknown`, `format_invalid`,
`format_unsupported_board`).

| Reader                                       | Format                                                 | Notes                                                                                                                                                                                                                                                                                |
| -------------------------------------------- | ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `fromKla(json)`                              | Keyboard Layout Analyzer JSON (KLA, KLAnext and forks) | `standard` (ANSI), `european` (ISO), `ergodox` and KLAnext's `matrix` boards, key indexes from their QWERTY key sets; a key sits at its `id` (KLAnext's order); no dead keys exist in the format.                                                                                    |
| `fromKalamineToml(doc)`                      | Kalamine TOML (parsed)                                 | ISO, ANSI and ERGO drawings; `full`, or `base` (with the 1dk column) and `altgr`; `[spacebar]`; a blank level takes the case Kalamine gives it.                                                                                                                                      |
| `fromKalamineJson(json)`                     | Kalamine / x-keyboard JSON                             | `keymap` and `deadkeys`.                                                                                                                                                                                                                                                             |
| `fromXkb(text, variant?)`                    | XKB symbols                                            | base, Shift, AltGr and Shift+AltGr, in the order the key type gives them (Ergopti's own seven-level type included); `dead_*` keysyms composed as X11 does; `include` lines are reported.                                                                                             |
| `fromKlc(text, scancodes)`                   | Windows KLC                                            | SHIFTSTATE columns 0, 1, 6, 7; `DEADKEY` tables; a `%%` cell types its `LIGATURE` row; a row without its cell is reported.                                                                                                                                                           |
| `fromKeylayout(text, id, convention, tools)` | macOS .keylayout                                       | through the layout composer's reader; its refusals become `format_invalid`.                                                                                                                                                                                                          |
| `fromDof(json)`                              | Oxeylyzer DOF (libdof)                                 | `ansi`, `iso`, `ortho`, `colstag` boards and a custom board of the ANSI or ISO shape, from the anchor; `main`, `shift` (or libdof's generated one), `altgr`, `shift_altgr`; other layers, magic keys and combos reported.                                                            |
| `fromGenkey(text)`                           | genkey layout                                          | name, three key rows (first character of each word, lower case), three finger rows; a file without an extension or a `.txt`.                                                                                                                                                         |
| `fromRows(input)`                            | cmini JSON, plain rows                                 | base layer, upper case on Shift; a key off the three rows (a cmini thumb) is reported.                                                                                                                                                                                               |
| `fromKbe(bytes)`                             | KbdEdit .kbe                                           | header checked, then refused (`format_kbe_encrypted`): the body is encrypted with a key only KbdEdit holds (below).                                                                                                                                                                  |
| `fromCyanophage(text)`                       | cyanophage playground link or string                   | the `layout=` value: 34 characters (three rows of 11, the 11th keys on BracketLeft, Quote and the key left of Z, then the thumb), 33 or 35, or 30 (three rows of 10); `^` is Shift, `$` is `=`; a thumb letter goes on the left thumb rest key (NonConvert), a 35th key is reported. |
| `read(name, text, tools)`                    | any of the above                                       | recognized by content and extension (Oxeylyzer's legacy `.kb` as rows); a file that places no character is refused.                                                                                                                                                                  |
| `readText(text, tools)`                      | any of the above, pasted or dropped as text            | `detect(text)` names the format from the content alone (a line of 30 characters is three rows); the pages show it as the user types, by `formatNameKey`.                                                                                                                             |
| `readBytes(name, bytes, tools)`              | any of the above, from a picked file's bytes           | a .kbe by its header, else `decode(bytes)` (UTF-16 by its byte-order mark, else UTF-8) then `read`.                                                                                                                                                                                  |

### Formats of other keyboards

Each of these readers lives in a file of `src/common/readers`, loaded after `layout_formats.js` and `layout_us_keys.js`, and joins it with `add` (its name, the extensions of
its files, how its content is recognized, its reader). A format of this list is recognized by its content alone, before the
others.

| File                         | Format                                             | What is read                                                                                                                                                                                                                                        |
| ---------------------------- | -------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `layout_formats_keyman.js`   | Keyman `.kmn`                                      | the rules of one key, by its place on a US keyboard, and what a dead key makes of the next one; the first rule of a key wins, as in Keyman; a rule that looks further back is reported (`rule`); a key without a rule types what a US keyboard does |
| `layout_formats_system.js`   | Android `.kcm`                                     | the keys and those `map key` renames, `base`, `shift`, `ralt` and both; a combining accent is a dead key                                                                                                                                            |
| `layout_formats_system.js`   | Portable Keyboard Layout `.ini`                    | the columns of `shiftstates` 0, 1, 6 and 7 by scan code, and the numbered dead keys                                                                                                                                                                 |
| `layout_formats_touch.js`    | HeliBoard and FlorisBoard JSON, HeliBoard's text   | the rows from the left, a row of digits above them, Shift, and the signs of a key held down                                                                                                                                                         |
| `layout_formats_touch.js`    | Unexpected Keyboard XML, AnySoftKeyboard XML       | the same; the corners of a key are the signs of its long press                                                                                                                                                                                      |
| `layout_formats_firmware.js` | QMK (Configurator JSON, `keymap.c`), ZMK `.keymap` | the first layer, on the keyboards of `BOARDS`, known by how many keys they have; the tap of a key with two roles                                                                                                                                    |
| `layout_formats_firmware.js` | Kanata and KMonad `.kbd`                           | the first `deflayer` over `defsrc`, aliases included                                                                                                                                                                                                |

QMK, ZMK, Kanata and KMonad name keys and not characters: their letters are those of a computer set to US QWERTY. Their
other layers are reported (`layer`), since a layer of functions is no layout. What a touch keyboard gives held down comes in
the result's `held` for a page that asks for it (`tools.held`, the phones), and is reported elsewhere (`held`).
Their samples are in `tools/test/fixtures/layout-formats/own/`.

Every refusal has a stable code (`format_unknown`, `format_invalid`,
`format_unsupported_board`, `format_kbe_encrypted`, and the strict ones that
say where and how to fix it: `format_syntax` with the line and column of a
JSON or TOML error, `format_duplicate` with both places of a character on
two keys, `format_length` with the count of a cyanophage string,
`format_unrecognised` for a pasted text of no known format) and every loss a kind
(`key`, `keysym`, `include`, `ligature`, `dead_key_rules`, `dead_key`,
`multi_character`, `layer`, `rule` for a DOF magic key or combo, `special` for
a DOF modifier or layer key on a character key, `character` for one a writer
cannot write); `refusalMessage(error)` and `lossMessage(entry)` turn them
into `layout_analysis.formats.*` locale keys, which the editor and the Comparer
show in the user's language. A malformed file is refused with one of those
codes, never a crash (`tools/test/test-layout-formats.cjs` cuts and overwrites
real files from a fixed seed). `EXTENSIONS` lists the file types the pages'
pickers offer: the site's and the Windows and Linux app's webview pickers take
it as their `accept` list, the macOS app's open panel offers the same list from
the layout defaults (`source.pick_extensions`). A genkey layout has no
extension in genkey's own folder: the pickers offer `.txt`, which the editor's
genkey download writes, and a file opened without an extension is read when
its content is a genkey layout.

KLAnext's boards beyond KLA's are its `matrix`, `janiso` and `ergolinear`,
all read. The matrix key set is the key each index of KLAnext's own QWERTY
matrix layout types (`layouts/qwerty.en.matrix.json`, `kb.js`
`KB.keyMap.matrix`), its center block, thumb, page and arrow keys reported
when they carry a character. `janiso` is no JIS board despite its name
(`KB.keyMap.janiso`: four unstaggered split rows of 14 keys and 11 bottom
keys); it is read the same way from KLAnext's QWERTY on it
(`layouts/qwerty.za.janiso.json`), which puts `[` `\` `` ` `` left of the
letter rows and `]` `-` `'` right of them, so a character there takes the key
its QWERTY character has on ANSI. The left outer column's number-row key
(index 1), which that QWERTY leaves empty and Hands Down Neu's janiso files
give `` ` `` `~`, takes the ErgoDox's key at the same place,
`LeftOuterNumber` (every ANSI code is another index's): measured on the
ErgoDox, a key the other keyboards lack. KLAnext's layout list (`db.js`) holds no
`ergolinear` layout (`KB.keyMap.ergolinear`: three split rows of 12 keys, no
number row), so its keys are placed by position, as on the Corne: the ten
middle keys of each letter row, Quote right of the home row, the right
thumb's first key as the space bar; Hands Down's ortho files are on it, and
the thumb letter of Alt-ex, -nx and -tx reads to the left thumb key.

KbdEdit .kbe, reverse-engineered from the committed exports
(`packages/layout/layouts/catalog/common/bepo/kbdedit`, `packages/layout/layouts/catalog/platforms/windows`): a UInt16
length and the ASCII signature « KbdEdit export file », a UInt32 version (5),
a UInt32 field (0x40, 0x7c or 0x7f), a UInt16 length of the rest of the file,
then the body. The body has the byte statistics of random data (7.96 bits per
byte on 4 KB), no zlib, deflate or gzip stream starts at any offset, and the
exports of Ergopti 2.2.0 and 2.2.1, which differ by a few keys, share no
8-byte run: it is encrypted, so neither a reader nor a writer can be built
from the files alone, and decompiling KbdEdit would break this project's
clean-room rule (packages/layout/editor/docs/layout-generator-kbdedit-parity.md). The Studio
refuses a .kbe with that reason and points to KbdEdit's .keylayout export; for
KbdEdit, the Studio's .keylayout and KLC downloads are what it imports.

The standard accents (grave, acute, circumflex, tilde, diaeresis, cedilla…) a
format names without a table compose by Unicode normalization: the letter
followed by the accent's combining mark, normalized to one character. Writers:
`toSource(layout)` gives an Ergopti layout source the source model validates;
`toKla(layout, fingering)` a KLA JSON on the european board; `toKalamineToml`
a Kalamine ISO `full` drawing, listing what Kalamine cannot hold (another dead
key, several characters on one key); `toDof` a DOF on libdof's ISO board
anchored at its top left key, all four levels written; `toGenkey` and
`toCmini` the base characters of the three letter rows with their fingers,
listing a dead key, a repeated character and the levels above the base.

A layout with levels of its own (« Levels » above: the Neo family's Mod3 and
Mod4) keeps them in its source: `toSource` writes each modifier as a held
custom modifier on every key that holds it (Neo's Mod3 on Caps Lock and the
ISO key left of Enter, its Mod4 on the key right of left Shift and AltGr) and
each level as a layer of its id held by Shift and its modifiers, so the
source format needs no new field and stays at version 1; a dead key typed in
another one's state is an `input_dead_key` rule. `fromSource(doc, fingering,
codes)` reads such a source back (`sourceHoldSets` says whether it has such
levels): each modifier labeled by its id (`mod3` → « Mod3 ») and pressed,
for a key of either hand, by its keys of the other hand first, as the
library declares them. The editor's reading of its document
(`analysis_panel.js` `layoutFromEditorDoc`, which the editor's exports, its
analysis and its « Compare » take) uses it for such a source, since no
.keylayout holds a custom modifier; every other source reads through its
compiled .keylayout as before. The four-level writers name what they cannot
carry (`levelLosses`): KLA and Kalamine write the third and fourth levels
where they put AltGr (`level_as_altgr`, « level Mod3 written as AltGr ») and
leave out each further level (`layer`, « layer Mod4 left out »); genkey and
cmini name each level by its label; DOF writes every level on a layer of its
id (libdof reserves only `main` and `shift`) and names the keys holding them
(`level_keys`), which DOF has no word for. A share link carries the levels
and their modifiers (`v` and `m` beside the rows); a page that predates them
refuses the link as `link_invalid` instead of reading four levels.
`tools/test/test-layout-editor-levels.cjs` takes Neo 2 through the editor's
start, its TOML save and reload and that reading, and checks every export and
the drivers' emulation table. A
.keylayout is written by the layout
source compiler from the source `toSource` builds (the editor's macOS
download). `tools/test/test-layout-formats.cjs` holds the readers to the
repository's own files of Ergopti 1DK v2.1.2 (its Kalamine TOML, JSON, KLC,
XKB and .keylayout) and to third-party files (xkeyboard-config's XKB, Colemak
Mod-DH's KLC, libdof's DOF, their sources and licenses in
`tools/test/fixtures/layout-formats/third-party/README.md`), and holds import,
export, import to the same layout on every committed KLAnext JSON (ISO and
ErgoDox), on bépo's, Ergopti's and KbdEdit's own .keylayout files and, for
DOF, genkey and cmini, on each of those layouts. A KLC `DEADKEY` result ending
in `@` chains to another dead key. An XKB key's levels are its first keysym
list, after a `type[Group1] = …` assignment or as `symbols[Group1] = [ … ]`;
a keysym named letter then accent (`scircumflex`) composes.
`tools/test/analyzer-formats/layout_formats.read_xkb.test.cjs` holds the XKB
reader to the .keylayout each shared conversion vector and each published
Ergopti XKB file was written from, and its standard dead keys to libX11's
Compose table (`tools/test/fixtures/layout-formats/libx11/`). An XKB file writes
a stand-in keysym for a cell of several characters and for a dead key of its
own; its Compose file, which the reader is not given, says what they type, so
those are reported. The
« Comparer » page adds an imported layout to the comparison and shows that
report.

## Comparer page

Layout of the page, top to bottom (maintainer, 2026-11-18): the title and
« Copy the link »; the tab strip (`#la-tabs`), « Home » first; the status; then
the chosen tab's panel. « Home » (`#la-panel-home`) holds what the comparison
is made of: two cards side by side (stacked on a phone), the corpus (with the
text mode under it on « Ma frappe ») and « Text and keyboard » (keyboard,
format); the folded layout list; and the score settings folded in one
« Réglages du score » section. The other tabs are the results, under their
« Layouts shown » filters, which « Home » hides. A fresh visit opens « Home »,
a link to a comparison (`corpus` or `layouts`) its ranking. While a corpus
loads, the status says so and the results carry `aria-busy`.

**Pareto and Trace tabs** (2026-11-25, ideas seen in the Layouts Wiki
playground, [the comparison](layout-analysers/layouts-wiki-playground.md)).
« Pareto » places the complete layouts the filters keep on two values, the
mark or any metric the score weighs one way (default SFB against LSB), each
read « better to the right and up »: the frontier (`E.pareto`) filled and
joined, the layout of « One layout » ringed, the spread of the horizontal
value with that layout's place in words, and a table (values, Pareto layer,
« beaten by ») that says every point. Incomplete layouts are left out (their
low counts are no trade-off) and counted in the summary. No weight enters the
frontier. « Trace » types a text (the locale's sample until the visitor
writes one, kept with the conveniences) on the Principal layout and the
optional Comparison one (`E.traceText`): the events of the text side by side with their
difference, then for each layout a strip of characters over their keys (each
key in its finger's hue with its finger printed under it, a key of a
penalized pair or triple outlined; aria-hidden), the same keystroke by
keystroke as a table, and the penalized pairs and triples in words.
« Copy the link » on either tab carries it (`tab`), the Pareto values
(`px`, `py`) or the trace's text, with the frame's two layouts (`details`,
`versus`), so a shared view opens as it was. Every result tab but « One
layout » (its own pickers) and « Other analysers » shows the Principal and
Comparison frame above its panel (`#la-frame`, `FRAME_TABS`, an idea seen in
the Layouts Wiki playground's Main and Comp pickers): it sets the detailed
layout and the one it is compared with, the same two « One layout » shows;
the Principal's rows of every figure are highlighted (`la-selected`) and the
Comparison's edged (`la-versus`), the Pareto ring and the trace follow them.

**Quantiles of the spread** (2026-11-25, an idea seen in the Layouts Wiki
playground's Ranking view, which snaps its range to P0, P10, P25, P75, P90
and P100). Under the Pareto tab's spread of the horizontal value, dashed
marks place P10, P25, P50, P75 and P90 of the layouts shown (named under the
strip on two alternating lines), and a table lists P0 to P100 with their
values (linear between the two nearest ranks, `SPREAD_QUANTILES`).

**Smoothed distribution of the spread** (2026-11-25, an idea seen in the
Layouts Wiki playground's Ranking view, which draws a smoothed curve of the
library on one metric). Above the strip, `E.densityCurve` draws a Gaussian
kernel density of the values shown, its bandwidth by Silverman's rule of
thumb, over the strip's range and scaled so its peak fills the band. The curve
is decorative (`aria-hidden`): the quantiles' table says the same in numbers.

**Principal − Comparison on every tab** (2026-11-25, an idea seen in the
Layouts Wiki playground, whose views show Main, Comp or their difference).
Under the filters, every frame tab but the trace (which counts its own
difference per event) opens a folding table of the Principal and Comparison
layouts on its values, with their difference (Principal − Comparison) and
which one it favors in words (▲ better, ▼ worse, = equal, not scored): the
mark and the overview's leading metrics, a themed tab's metrics, each
finger's share of the presses on « Fingers » and « Heat maps » (better the
closer to the ideal load), the Pareto tab's two values. Without a Comparison
it says how to choose one. The Pareto chart and spread mark the Comparison
with a dashed square beside the Principal's ring, and « One layout »'s
words name the Comparison's mean effort and the gap.

**User metrics over key windows** (2026-11-25, an idea seen in the Layouts
Wiki playground's metric queries). « One layout » holds « Your metrics »: each
a name, a window (adjacent key pairs, skipgrams, key trigrams) and a query in
the values query's language (`E.compileQuery`, which now reads negative
numbers). `E.windowMetrics` walks the key stream `analyse()` measures, over
the windows the metrics count (the movement table's), and gives the share of
them the query holds for. A query names each key's values by place
(`finger1` 1 index to 4 pinky, 0 a thumb; `hand1`; `row1` against the home
row, −1 above; `reach1` in mm; `thumb1`, `home1`), a pair's own
(`rows_apart`, `columns_apart`, `distance`, `same_finger`, `same_hand`,
`same_key`) and the stream visitor's events as yes-or-no values (`sfb`,
`lsb`, `redirect`…; `E.windowNames`). Shown with the Principal, the
Comparison and their difference, measured on every layout shown on request
(one per slice), never scored; at most `WINDOW_MAX_METRICS` (12), kept in the
browser with three examples on a first visit, named in the page's language
until renamed. The Help tab's « Write your own metric » documents the
language.

**Tap-holds analyzed as holds** (2026-11-25, an idea seen in the Layouts Wiki
playground, which models tap and hold keys). An editor document's tap-holds
reach the analysis through `LAYOUT_FORMATS.withTapHolds`, on top of either
reader (the compiled .keylayout or `fromSource`): each layer a tap-hold holds
that types becomes a level of its own (`hold_<layer>`), held by that
tap-hold's keys (the other hand's first, as Shift); a tap-hold holding one of
the layout's own modifiers (or Right Alt, as AltGr, on a layout with levels)
adds its key to that modifier's. Such a key is in its modifier's `tap_keys`:
it types its tap when tapped (its tap text, else the base character of the key
it taps), and the engine accepts that a modifier key types only for those. A
key never holds its own level to type (`offerCells`). Not analyzed: a
tap-hold holding Shift, Control or a modifier with no level, or Right Alt on a
layout of four levels with no held layer. `E.tapHoldReport` gives each
tap-hold key's taps, holds, the share of its taps rolled into a key of its
hand (a fast roll reads as a hold: the misfire risk of home-row mods) and the
share of its holds typed by its own hand; the editor's panel and « One
layout » show it, never scored. The other analyzers read a layout of its own
levels on its first four (`analyser_scores.js` `fourLevels`).

**Help tab** (2026-11-25, an idea seen in the Layouts Wiki playground's Docs
pane). « Help », before « One layout » (which stays last), holds one titled
section per common task: compare two layouts, rank on a metric, read the
Pareto frontier, see where a cost comes from, find the words behind a bad
pair, blend corpora, share a view. Static text through `layout_analysis.help.*`
in every locale, its prose kept under 80 characters a line; no filter or
layout frame applies to it. The editor and the Optimizer have theirs too: the
editor's last tool, « Help » (`HELP_TOPICS` of `editor_page.js`, start, change
a key, layers, undo, versions, the live score, save, use the layout), and a
folded card under the Optimizer's header (`#lo-help`, its heading the
disclosure's label: corpus and start, what may move, run, read the result, use
it, compare with what exists). Their texts quote each locale's own button
labels, so a renamed button and its help agree.

**Corpus picker.** One native `<select>` (`#la-corpus`), shared by the
Comparer, the editor's panel (`#la-panel-corpus`) and the Optimizer
(`#lo-corpus`) through `LAYOUT_ANALYSIS_FILES.fillCorpusPicker`: the user's own
texts first under « On this PC » (« My typing », listed at once while the app
reads it, then the pasted text or file), then one `optgroup` per language of
the built-in texts, the language with the most texts first and its name from
`Intl.DisplayNames` in the page's language, code last under « Source code ».
Inside a language the texts follow the `corpora.json` kinds' order, and each
entry says its kind (« Germinal · Books »; `layout_analysis.corpus.entry`).

Why one control (maintainer, 2026-11-18): the « Language » and « Kind of text »
filters that stood beside it only narrowed a list whose groups already say the
language and whose entries now say the kind; with 44 texts in six groups a
grouped list reads at a glance, and two extra selects cost a phone two rows
and the keyboard two stops. A native select keeps the platform's own keyboard
path (arrows, Home and End, type-ahead on the title, which therefore comes
before the kind) and announces each group to a screen reader, the same in
WebView2, WKWebView, WebKitGTK and every browser, which a custom WAI-ARIA
combobox would have to rebuild and test on each. A searchable combobox is
worth it past some hundred entries, not here. « My typing » stays first in
« On this PC » and is not a language: the keystats store mixes every language
and code the user types. The filters' saved `corpusFilter` is no longer read
or written; the chosen corpus stays `corpus`, so saved choices load as they
were. The Optimizer's own « Language » select went the same way (its saved
`language` is ignored).

**Layout list.** One column in alphabetical order under a heading per first
letter (`h3.la-letter`, sticky while the list scrolls; the accent removed, so
« É » is under « E », a digit or a sign under « # »), with a letter index
(`#la-letters`, a named navigation of links) that scrolls to a heading and
gives the focus to its first layout (maintainer, 2026-11-18: the old grid of
columns made finding a layout by its first letter hard). The search
(`#la-filter`) reads the name, id, family and authors without accents or case,
every word of the query in any of them; `#la-pick-count` (a status region)
says how many layouts are shown and ticked. A ticked layout carries the
accent's soft fill and an edge bar besides its ticked box, and its authors
sit beside its label, so the box is named by the layout alone. « Origin »
(`#la-pick-origin`: the Ergopti layouts, the references, the user's own, or a
library collection by its `layout_library.json` `name`) and « Language »
(`#la-pick-language`) narrow the list too (saved as `pick`); « Select all
shown » and « Deselect all shown » follow the search and filters, « Tick every
layout » and « Untick every layout » the whole list.

**Filters.** A bar under the tabs says what is compared (the text, the
keyboard, how many layouts, the score's preset); each of its buttons opens one
sheet beside the results (`#la-side-<name>`, alone on a narrow page), so a
change is seen at work. In the layouts' sheet, « Layouts shown »
(`#la-filters-box`, its summary counting the layouts kept) holds the filters
every view draws from: name, family, origin, language, completeness
(complete, incomplete or both) and a score range, with « Show every row and
the default columns »; saved in `table`.

**Tabs** (`#la-tabs`, in `comparer/markup.js`): the ranking, one layout, two
layouts face to face, the metrics. Each has one hue
(`_generated/subject_hues.css`) and one or more views (`#view_<name>`, in
`comparer/views_markup.js`); the chosen tab and view carry `aria-current`, a
bar and heavier text, so color is never the only cue. The last view the
visitor chose is saved as `tab`; a link naming `details` opens « One layout ».
A view opens on its answer: one sentence, one figure and one chart computed
from the comparison on screen (`comparer/answers.js`), with the chart's values
as a table. Two values within 1 % of each other are said to be level. Only the
view on screen is drawn, after each analysis and when it is shown. The search
field finds a metric and opens the view that holds it.

- **Overview**: the mark chart (QWERTY reads 100, so each value says its
  gap to QWERTY by itself; bars from 0, a layout costing twice QWERTY's,
  a mark at or below 0 drawing none; each bar opens the details with a click or
  Enter), the best complete layout shown by its mark and by nine metrics as
  tiles, and the sortable ranking (header buttons, units in the headers, its
  columns the viewer's: `#la-table-options`; the score column and its
  filters read the mark). « Difference to … »
  (`#la-table-relative`, saved as `table.relative`) writes every metric
  column as its difference to the reference layout, in the metric's unit,
  and the mark as its difference to the reference's (one mark is 1 % of
  QWERTY's cost), with ▲ or ▼ and the
  verdict in words (`E.diff`); the sort stays on the values. The reference
  is `reference_layout` of the model (`E.referenceLayout`): QWERTY on every
  corpus (maintainer, 2026-11-23); it is analyzed on the same text when it
  is not compared. A metric reads as a difference, not a ratio (Alt Alpha
  Ranker divides by QWERTY's value): it stays defined where the reference's
  value is 0 (QWERTY's unsupported share on English, its direct digits). The
  mark is already an index on QWERTY ([Mark](#mark)), so its difference is
  in % of QWERTY's cost.
- **Fingers and hands**: the finger load against the ideal as a heat table
  (each finger's share, its signed gap to the ideal under it, the cell the
  stronger the wider the gap; the ideal load is the first row), the hand balance (both hands in one bar, the middle marked,
  the most balanced first), and a chart per metric.
- **Bigrams**, **Trigrams**, **Rows and distance**, **Coverage and more**: one
  bar chart per metric of `TAB_METRICS` (every engine metric is in exactly one
  tab), its direction in words (« lower is better », « higher is better » or
  « not scored »), the better first and the incomplete layouts last; then the
  tab's sortable table. Trigrams adds the six trigram classes as a stacked bar
  per layout; rows adds the row usage stacked bar (the home row's value
  written) and each finger's travel as a heat table on the heat scale.
- **Heat maps**: the first 2 to 12 layouts shown side by side
  (`#la-heats-count`, 6 by default), each key colored by the presses, the
  score or any per-key metric (`#la-heats-metric`), on one scale for all
  (`#la-heats-shared`, the default) or each its own. The space bar's share of
  the presses dwarfs every letter, so the scale is the other keys' and the
  legend's strong end reads « ≥ »; the space bar is drawn at that end. Each
  board has its values as a folded table and opens the layout's details.
- **Other analyzers**: `comparer/analyser_tab.js`, below.
- **One layout**: the details, a list of the compared layouts on top
  (`#la-details-layout`).

Every chart is read as a table by assistive technology (rows of row header and
cell, named by its heading), and every figure has a table: the themed tabs'
sortable tables, the stacked figures' and boards' folded tables. The user's
own layouts take the accent color in the bars and an accent edge in the tables
and tiles. In the Comparer every figure is drawn in its tab's hue: a heat
scale runs from the card's color to that hue (`--la-heat-1` to `5`), the parts
of a stacked figure are shades of it, each named by its legend, and a loss is
gray with its sign. The editor's key colors keep the heat scale of theme.css
(`--theme-chart-heat-*`, the maintainer's request of 2026-11-18), from blue for
the least through green, yellow and orange to red for the most. Each scale
keeps its legend, tooltips and table (`tools/test/test-heat-scale.cjs`). At phone width a bar takes the whole width under its label
and the page never scrolls sideways (`layout-editor.playwright.cjs`
`exerciseComparerPicker`, every tab in light and dark).

The details show: « Compare with » (`#la-versus`, another
compared layout: its value and the difference beside every metric and the
score, from `diff`, each with ▲ better, ▼ worse, = equal or « not scored » in
words); the key heatmap on the heat scale with its legend (0 to the largest
key's value), board positions in % so it shrinks with the
page; its « Level shown » choice (`#la-heat-level`, and `#la-heats-level` for
the side-by-side heat maps) lists every level of the layouts drawn (Base,
Shift, AltGr, Shift + AltGr, and Neo's Mod3, Shift + Mod3, Mod4, Shift + Mod4,
Mod3 + Mod4, from `levelsOf`), each key showing what it types there (nothing
where it types nothing) while the colors stay the key's value over all its
levels; each key's name and tooltip also list what it types on every level
(`layout-levels.cjs` `exerciseComparerLevels`); under it each finger's share of the non-thumb presses (its ideal load
marked), hands and rows under it and the contributions beside it; every
metric; « Typed via » (the share
of the characters typed otherwise than their cheapest way alone, then the
twelve most frequent characters concerned, each way with its share,
`typingRows`); the simplicity rules, each with its value or « not measured ».
The ranking has a column each for the distinct characters (a count), the
coverage bonus and the simplicity bonus. An incomplete layout keeps its rank
after the complete ones in the chart and the table, carries « incomplete:
lacks … » beside its name (in words, not by color alone; its bar is faded),
and its details say why it ranks there. The chart colors are tokens of
`style.css` checked with the dataviz palette validator in light and dark.

The other analyzers' view (`comparer/analyser_tab.js`) shows each analyzer's score, or
its rank of the layouts scored so far (`#la-analysers-view`: 1 for its best,
ties shared, the cell on the blue ramp with the rank written); every column
sorts from a header button that says its order in `aria-sort`.

Two folded figures follow the worst pairs (row jumps are among their events
and the heatmap's choices):

- « Key pair matrix » (`#la-matrix`, from `bigramMatrix`): the 32 busiest keys
  on both axes, first key by row and second by column, each cell colored by
  its share of the pairs (the heat scale) or by its score points
  (gained blue with « + », lost orange with « − », into the neutral surface),
  with a legend and units. It scrolls inside its own focusable box, never the
  page, at phone width; each cell names its pair, share, count, kind and
  points to assistive technology, and the 100 most frequent pairs are a
  sortable table below.
- « Effort per word » (from `wordEfforts` on the corpus's word table): the
  mean per word typed, the share of the occurrences in ten ranges of effort,
  and the 15 hardest words with the metric that costs each most. A corpus
  without a word table (« My typing ») says so.

« Copy the link » (`#la-share`) writes the comparison's address: the framing
page's (the site's `/studio/comparer` or `/ergopti/benchmarks`, which hand
the link parameters on to the frame through `apps/site/src/web/lib/js/comparerLink.js`),
or `https://ergopti.fr/studio/comparer` from a page with no web address (the
app), or `LAYOUT_ANALYSIS_HOST.shareUrl`. It names `corpus` (a built-in one),
`keyboard`, `format`, `layouts` (comma-separated ids of the library layouts
ticked), `details` and `versus`. The user's own layouts and texts never go in
it, and the message says so. A link's layouts are shown without replacing
the visitor's saved selection until they check or uncheck one.

`packages/analysis/analyzer/src/web/index.html` is the « Comparer » tab: corpus
(built-in, pasted text, or a .txt, .md, .csv, .html, .docx, .odt or .pdf file (`pdf_text.js`: its text, no library; a locked or scanned PDF refused) read in
the page), keyboard, layout selection, the global score chart, the sortable
ranking, each layout's contributions, finger load and metrics, and the weights
editor with « restore the defaults ». « Réglages du score » is split into
sections, each with its heading, a decorative icon and an accent slot of
theme.css « Chart look » on its edge (never on text, so the text keeps its
contrast): import, export and reset; the weights, in six titled groups
(`WEIGHT_GROUPS` of `comparer_page.js`: same finger and stretches, rolls and
redirects, finger and hand load, rows and position, access method, coverage
and simplicity bonuses; every weight in one); the ideal finger load, its
inputs beside a picture of the hands whose bars follow them; the shortcuts;
the compact boards; the fingering. Each weight is a card: its name labels its
input, the points a unit is worth and the metric's « i » definition (one
source with the popover) describe it. The grids fall to one column under
240 px, so the panel reflows at 320 px. The site embeds it like the editor
(`?lang=<code>`); the app's Studio window loads the same page. A link may add
`corpus=<built-in id>`, `keyboard=<id>`, `format=<id>`, `layouts=<id,id>`,
`details=<id>`, `versus=<id>`, `blend=<id>:<weight>,…`, `tab=<tab id>`, `px=<value>` and `py=<value>`
(the Pareto tab's two values) and `text=<trace text>`: the page opens on them over the
visitor's saved choice without saving them, and names an unknown value in the
console, keeping the saved choice. The site's benchmark page
(`/ergopti/benchmarks`) frames it this way (`fr_nemolivier`, `iso`), so its
results are the Studio's: the shared library, engine and corpora, with no
list or metric of its own. A host may
define, before the page script runs (or pass as `mount`'s `host`):

```js
window.LAYOUT_ANALYSIS_HOST = {
	corpora: [{ id: 'my_typing', title: '…', tables: { chars, bigrams, trigrams } }], // listed first, selected
	layouts: [{ id, name, rows, dead, command }] // the user's own layouts, ticked
};
```

Data that arrives after load (the app's keystats tables, fetched on the user's
request; the user's own layouts) goes through
`window.LAYOUT_ANALYSIS_COMPARER`: `setCorpus({id, title?, tables, default?})`
adds a corpus, listed first and selected when `default` is true, or replaces
the tables of a listed one without changing the chosen corpus (analyzed again
only when it is the chosen one), and
`addLayouts([layout, ...])` adds or replaces layouts, ticked, and `setFormat(id)`
chooses the keyboard format (the app's Studio passes the editor's « Format »). The
editor and the Comparer store that format once for both (`corpus_files.js`
`saveFormat`), so the site's two framed pages share it too; on the site the
editor's « Compare with other layouts » keeps the layout in the tab's storage
(`handOff`), the Studio opens « Comparer », and the Comparer ranks it
(`takeHandoff`). The layouts open in « Éditer » are listed as personal
layouts (ids `editor_<layout id>`), ticked when they appear: the editor sends
each tab's analysis layout after its autosave delay (`publishEditorLayouts`),
and the Comparer follows (`onEditorLayouts`: the same page through an event, the
site's other frame through localStorage and its `storage` event).
Until the user checks or unchecks a layout, the checked layouts follow the
keyboard: every layout listed (maintainer, 2026-11-18: the whole library, the
references and the user's own), but of a family that ships one layout per
board (registry `geometry`: Ergopti and Ergopti ANSI) only the one of the
keyboard's geometry, ISO for a split or ortholinear board; the other stays
listed, unchecked. A saved selection stays the user's. Scoring the whole
library (649 layouts on 2026-11-19) takes 2.5 to 7.6 s of engine time (V8:
some 3 to 10 ms a layout, a book to a million Wikipedia sentences), too long
for one task, so `analyse` scores one frame's worth of layouts at a time (`page_turn.js`), at
most `ANALYSE_SLICE` (4), and
yields to the page between slices (a `MessageChannel` turn, not a clamped
timer): the status counts « Scoring the layouts: n of N », and the best so far
(chart and leaders, not the table nor the other tabs, and nothing behind
« Home ») is drawn at most every `PARTIAL_RENDER_MS` (400) and at most once per
`PARTIAL_RENDER_FACTOR` (4) times its own cost. A full redraw after each 400 ms
had cost 300 to 800 ms each time: Chromium took 9.3 s (a book) and 25.8 s
(Wikipedia) for the whole pass, against 4.0 s and 6.7 s now. The results stay
`aria-busy` until the last slice, and a newer choice abandons the running pass.
The chart keeps its 40 best bars (`CHART_MAX_BARS`); the table sorts, its
« Layouts shown » filters narrow it and the user's layouts keep their accent.
The final table of every layout is still one task of up to 0.5 s (a
virtualized table would remove it). The page also
listens for the app's `studio-ngrams` DOM event (`detail` = the keystats tables)
and turns it into the « My typing » corpus (`my_typing`), the default in the
app. A host that inlines its pages defines `loadCorpus(id)` (a promise resolved
once `window.LAYOUT_ANALYSIS_CORPORA[id]` is set) instead of letting the page
load `_generated/corpus_<id>.js` by URL. `onResults` listeners get
`(results, tables, {keyboard, layouts})`, where `layouts` maps each id to the
layout object compared. A host `store` (`{list(), save(layout), remove(id)}`, each returning a
promise; the app's data folder, the site's IndexedDB) replaces `localStorage`
for the layouts imported from files.

On the site, the editor's default ranking (first corpus, ISO keyboard, no setting
changed) is computed by the build (`site-library-ranking.cjs`) with the page's own
`board/library_ranking.js`, and `board/published_ranking.js` serves it for that whole
key only; any other case, and the app, computes. « Essayer » and the trainer read
the library's layouts there as names until one is chosen (`site-layout-library.cjs`,
`board/library_layouts.js`). Neither file is committed.

### Numbers, units and headers

Every number the Studio shows goes through `info_popover.js`: `format()`
writes it in the language of the page's strings (`Intl.NumberFormat`, U+202F
groups in French), `t()` writes a whole number placeholder the same way, and
`measure()` / `withUnit()` tie it to its unit by a no-break space (the
percent sign where the language's Intl pattern puts it). Every table cell
writes its unit (`metricUnit()`, `analyserUnit()`); a rank alone does not.
A ranking column is headed by its metric's acronym when its name ends with
one (« SFB ») or by its name on two lines at most; its « i » popover gives
the full name, the definition (`layout_analysis.info.<id>`) and the formula
(`layout_analysis.formula.<id>`, or the formula of what the metric is a
share of, after the `of` of `METRICS`). `tools/test/browser/studio-numbers.cjs`
and `studio-headers.cjs` hold this in the rendered pages.

### Typed with the Ergopti+ shortcuts

« Frappe avec les raccourcis Ergopti+ » (`#la-shortcuts`, saved as
`plusTyping`; maintainer, 2026-11-26) beside the corpus picker types any
corpus with a text as an Ergopti+ user types it: each part of the text one of
the user's hotstrings writes is replaced by its trigger (« C’était très cool,
c’est vrai » becomes « Ct★ t★ cool, c★ vrai »), the rest is kept as written. The editor's analysis panel
(`#la-panel-shortcuts`, saved with the panel's choices) and the Optimizer
(`#lo-shortcuts`, saved with its choices and in its undo history) offer the
same option; the three pages share one module,
`packages/analysis/analyzer/src/web/shortcut_typing/shortcut_option.js` (global
`LAYOUT_SHORTCUT_OPTION`): the hotstrings read (`activeHotstrings`, the host's
`loadHotstrings` or the ticked sections, which the panel and the Optimizer
take from the Comparer until ticked there), the refusals, the transform and
its cache (`createTyper`), each layout's tables (`tablesFor`, `countsFor`),
its presses saved (`layoutSaving`), and the option's markup and report
(`markup`, `view`).
The transform is one pure module, `packages/analysis/analyzer/src/common/shortcut_typing/shortcut_typing.js`
(global `LAYOUT_SHORTCUT_TYPING`, also `require`-able), and the hotstrings
come from `_generated/hotstring_catalogue.js` (`LAYOUT_HOTSTRING_CATALOGUE`,
`npm run codegen:hotstring-catalogue:js`): every section of the feature
manifest's `hotstrings.<group>` rows, with the entries of the files the drivers
load (the shared catalogue, its language packs and the Ergopti extension's
bound files), their flags packed by `FLAGS`, the default end characters of
`Terminators.spec.js` and the magic key rule of `magic_key.json`. A manifest
section no file holds a table for (`space_around_symbols`, applied by the
drivers in code) is listed with `driver_rule` and no entries; a file section
no manifest row lists stops the codegen.

**Which hotstrings** (maintainer, 2026-11-26). Only the user's own: the
sections enabled in their configuration and their personal hotstrings, never
the whole catalogue and no « recommended » default. A host that can read them
defines `LAYOUT_ANALYSIS_HOST.loadHotstrings()`, a promise of `{sections:
["group.section", …], personal: [{trigger, output, is_word, auto_expand,
is_case_sensitive, is_case_sensitive_strict, final_result, priority?}, …],
terminators?: [{chars, consume}, …], cascade_max_arrows?: 1 to 10}` (the last
two default to the catalogue's: the user's own end characters and cascade
bound); the page
then says how many it read. Without one (the site), the page says it cannot
read them and lists the sections to tick (`plusSections`), none ticked by
default; with nothing enabled the text is typed as written.

The app's three hosts define it (`studio_hotstrings`, offered by initData
`studio_hotstrings`; packages/layout/editor/docs/layout-editor.md). The page sends the ids of
its generated catalogue, so no host repeats the codegen's choice of groups, and
the host answers which of them its engine has on (the section and its group,
master gates applied: Windows `Features`, macOS the expander's gates, Linux
`config.is_section_enabled`), the literal entries of the enabled sections of
the personal files it loaded (Windows `ReadPersonalToml` and
`PersonalFileControls`, the Lua drivers the shared TOML reader over the files
`personal_hotstrings.lua` or the catalogue manager loaded), each with its
resolved priority (`priority.lua` cascade), its enabled end characters (the
magic key's slot written ★, the stream's marker) and its cascade bound. A
template, an action or a private entry types no fixed text and is left out.
The Lua drivers share the read (`packages/features/hotstrings/src/common/studio_hotstrings.lua`,
its contract `common/tests/lua/hotstrings/studio_hotstrings_contract.lua`);
an unreadable personal file refuses the whole read (`hotstrings_unreadable`).

**Registration and expansion**, as the shared Lua engine
(`hotstrings/engine/matcher`) does: `is_case_sensitive_strict` compares
exactly, `is_case_sensitive` folds the case and types the output as written,
any other entry registers its small, Title and capital forms with the output
conformed (`trig_title`, `trig_upper` and the Shift signs of `'`, `,` and `.`),
a trigger with an inner space also with each no-break space; an `is_word`
trigger fires only after a character that is not a word character
(`is_hotstring_word_char`: every non-ASCII code point is one, ★ included,
except ’, the opening quotes and the no-break spaces); an `auto_expand` trigger fires on its last character, another on
an end character (kept, or swallowed for the consumed ★), the longer of the
two paths winning, with the no-break space before « : » and « ; » looked past;
a `final_result` expansion resets the buffer, which keeps 256 characters.
`expand(stream, registry, undos)` replays a stream that way.

**Cascade and priority** (maintainer, 2026-11-26: model them). After an
expansion the text it produced may complete one more hotstring, until the chain
holds `cascade_max_arrows` expansions (the manifest's default 3, or the host's
`cascade_max_arrows`; 1 is no chain): the chain stops at a `final_result` step,
at a step that matches nothing, when the same rule (trigger and kind) would
fire a second time (`ab` → `cab` terminates), and when an immediate step would
swallow the end character the chain carries. The application receives one net
edit, so a Backspace undoes the whole chain. Colliding triggers are
arbitrated by trigger length first, then by collision priority (maintainer
decision 2026-12-24), the priority following `individual > section > file > source tier`
(`priority.lua`; `priority.json`: bundled 10, package 30, personal 50), which
the codegen resolves into each section's `priority` (an entry's own priority is
the fourth element of its row) and a personal hotstring takes its own
`priority` or the personal tier. A final end-character entry of strictly
higher priority that is not shorter holds an immediate candidate back
(`final_end_outranks`), and an entry whose output is the text it replaces (a
mask) fires nothing and blocks the entries below it. A hotstring fires as soon as
it completes; a longer one that covers it is matched on the letters as typed and
takes its text back (`forward_typing.js`), so the planner may type the longer one
through the shorter one, and goes back on a shorter one that the text after it
would complete into a longer one. `compile` therefore takes the user's own end characters
(`terminators`, each slot swallowing its character or keeping it) and the
cascade bound, and registers beside each hotstring what its expansion becomes
once the chain has run on it alone (`addCascaded`), so the planner can find a
trigger whose net output is the wanted text (`gm` giving `gmail`, then `Gmail.com`);
the stream is proven again where it is used. Out of scope (settled on
2026-12-09, [maintainer decisions](../../../../docs/memory/maintainer-decisions.md#typed-with-the-ergopti-shortcuts-settled-scope-2026-12-09)):

- **The dynamic hotstrings** (`hotstrings.dynamic`: the dates, the personal
  information and its IBAN, phone and social security prefixes, the user's
  programmable rules): their output is computed when they fire (today's date,
  what the user stored, what their code returns), so no catalogue holds a text
  to look for in a corpus; the codegen lists no such group
  (`NON_CATALOGUE_GROUPS`).
- **The expansion delays** (`hotstrings.expansion_delay` and each entry's
  `delay`): a delay only refuses an expansion when the expander comes too long
  after the last letter, and a corpus carries no key timings. The model types
  every planned trigger at once, as a typist who means it does; and the
  hotstrings a text typed as written fires are undone with Backspace, the worst
  case, since a slow typist the delay would have spared cannot be told apart.
- **Outputs that press a key** (`{Enter}`, a line break or a tab): such a
  hotstring is left out and counted in `skipped`.

Measured on 300,000 characters of Swann with every section: 1.6 to 2 s (1.3 s
without the cascade and the tiers), the cascade changing nothing of the shipped
catalogue's total (its tables hold almost no chain); the golden vectors
(`cascade_*`, `priority_*`, `own_end_*`) prove each rule.

**Choice.** `toTyped(text, registry)` picks, by a dynamic program over the
text, the replacements that save the most keystrokes in all, never
overlapping: an output is replaced only where its trigger fires (word
boundary, and for a trigger that waits for an end character, the next
character is one, or else the trigger is typed with ★), and only when it
saves at least one keystroke, so a same-length correction (« c' » for « c’ »,
an accent) is not typed. The choice counts keystrokes as characters,
layout-free (settled on 2026-12-09): one stream for every layout, so one
transform per corpus (1.5 to 2 s per 300,000 characters) rather than one per
compared layout, and the ranking compares the layouts on the same keys typed.
What a layout saves is measured on it instead (below). On a tie the longest output wins, then
catalogue order. The stream is then typed through `expand` as it is built: a
replacement that would not give the text back (a longer trigger reaching into
the text before it, an expansion firing inside the trigger) is typed as
written, and a hotstring that the text typed as written fires (« l'été »
with the typographic apostrophe enabled, « ya » in Spanish) is undone by one
Backspace, as the drivers allow, and counted. So `expand(typed, registry,
undos)` always gives the text back. The report gives the characters, the
keystrokes (Backspaces included), the keystrokes saved, the undos, and each
trigger used with its count and saving, most saving first; the page shows the
totals and the ten most used.

**Presses saved per layout.** A character is not a press: a capital costs
Shift, an accent a dead key, the magic key AltGr on some layouts. `run` also
counts the text typed as written by the same rule (`plain`: the text, or each
word of a list followed by its space), and each layout is analyzed on both:
its presses saved are its `coverage.presses` (every press, modifiers and dead
keys included) on the text as written, less those on the keys typed, less one
Backspace per undo, with their share of the first (`layoutSaving`). A layout
that cannot type its magic key character has none (its left-out presses would
count as saved) and is named by `trigger_not_typeable` instead. The Comparer
lists every compared layout's (one more analysis per layout while the option
is on), the panel the edited layout's, the Optimizer the start layout's.

**In the Optimizer** the search's tables are fixed for a run: the magic key is
typed with the character the start layout gives it for the whole run, which
the page says (`layout_optimizer.plus_typing.magic_char`), and the library
comparison after the run reads the same tables. A built-in text needs its
file (the refusals above), « My typing » is refused as in the Comparer, and a
pasted or opened text keeps the page's size limits.

**The magic key on each layout.** The stream writes ★. Each layout types it
with the character its drivers give the magic key (`layoutMagicChar`, the
`magic_key.json` rule: ù on an AZERTY base, ; on a QWERTY one, ★ elsewhere,
replayed against `magic_key.cases.json`), so the tables are renamed per
character (`withMagicChar`) before that layout is analyzed. A layout that
cannot type that character is named in the report with its count
(`trigger_not_typeable`): the engine leaves those presses out of its measures
as unsupported characters, and the report says so instead of counting them
silently. A layout's own repeat and magic keys ([Ways of
typing](#ways-of-typing)) keep typing the stream like any text.

**Which corpora.** A pasted or imported text, and a built-in corpus of
format `text` or `tsv`, whose catalogue entry carries `text` (its path under
`static/` and how it is read). The site serves those texts, so
`LAYOUT_ANALYSIS_FILES.builtinText` fetches the file and reads it with
`sourceText`, the rule the codegen counts the tables with (byte order marks,
dead-key pairs, sentence numbers, the TSV column), one source for both. The
app ships the tables only, so there its host downloads the text (below); a
count table has no text (`corpus_has_no_text`).

**Built-in texts in the app** (agent decision, 2026-12-09, to review by the
maintainer). Measured on 2026-12-09: the 30 corpora of format `text` or `tsv`
hold 27.2 MB of text (9.9 MB gzip -9; the 5 word lists add 3.3 MB). Shipping
them would add that to every installer for an option few users open, and a host
reading a file « when present » has none in an installed app. So the host
downloads a text on demand:

- The codegen pins each text's `sha256` and `bytes` in its `analysis_data.js`
  entry and refuses a text past `studio.max_corpus_text_bytes` of
  `packages/layout/layouts/src/common/data/defaults.json`, the one bound of every host.
- The editor window defines `LAYOUT_ANALYSIS_HOST.loadCorpusText(corpus)` only
  when initData says `studio_corpus_text`; `builtinText` then uses it in place of
  `fetch`. It posts `studio_corpus_text {request, path, sha256, bytes, refresh}`
  and receives `studioCorpusText {request, ok, data}` (the bytes as base64) or
  `{request, ok: false, code: corpus_text_unavailable, detail}`. Bytes whose size
  or SHA-256 does not match are asked once more with `refresh: true`, then
  refused.
- The host accepts a path `corpus/….txt` or `.tsv` (no `..`, no `//`), a lower
  case SHA-256 and a whole size within the bound, and keeps the text in its cache
  folder as `studio.corpus_text_cache_folder/<sha256>.<ext>` (Windows
  `%LOCALAPPDATA%\Ergoptia\cache\`, macOS `~/Library/Caches/Ergoptia/`, Linux
  `$XDG_CACHE_HOME/ergoptia/`). Without `refresh` a cached file of the right size
  is read as it is. Otherwise it downloads the text at its public URL
  `corpus/<file>` below the parent of the paths manifest's `corpus` folder
  (`src/shared`) of the repository through `registry.raw_url_template`, on the branch the host resolves for the layout
  registry, to a temporary file, checks its size and renames it into place;
  two reads of one text share one download.
- macOS and Linux share the read
  (`packages/layout/layouts/src/common/engine/composer/studio_corpus_text.lua`, reached through the
  layout registry's `studio_corpus_text` entry and the editor window's
  `read_corpus_text`), over
  the layout registry's HTTP owner (macOS `core.network.adapters.http_client`,
  Linux `HttpClient.download`); Windows' `LayoutEditorWindow_StudioCorpusText`
  (`editor_window.ahk`) downloads through `LayoutRegistry_Request` (WinHTTP).
  A company proxy therefore behaves as for the layout registry. Linux and
  Windows stop the transfer past the size the page asked for; macOS's
  `hs.http` has no streaming bound, so it receives the whole response and
  refuses it by size before writing anything. `/usr/bin/curl --max-filesize`
  is no clean substitute: before curl 8.4 (macOS 11 to 13) it refuses only a
  length the server declares, not a chunked body, and the curl proxy prelude
  has no route client for the registry, which `hs.http` reaches through the
  system proxy.
- A failed download, a wrong size or a malformed request refuses with
  `corpus_text_unavailable` and its reason, logged; nothing falls back to
  another text. The shared contract is
  `common/tests/lua/layouts/studio_corpus_text_contract.lua`.

A word list (`word_frequencies`, « word count » lines, read by
`parseWordList`, the rule the codegen counts with) types each word alone,
followed by the space that ends it in running text, as often as the list says
(`toTypedWords`): its n-grams stay inside the word as the list's own tables
do, and the report is every word's, weighted (a word whose expansion carries
the space, « où » typed « ,x », types none). « My typing » already holds the keys typed
(`corpus_already_typed`). Each refusal is worded beside the option. A
transform takes about 1.5 to 2 s per 300,000 characters (Swann, every section),
so it runs in a Web Worker (`shortcut_typing_worker.js`, the job
`LAYOUT_SHORTCUT_TYPING.run`, which also counts the n-grams there), as the
Optimizer's search does, and on the page itself where no worker can start (a
page a host inlines has no URL to load one from); the last one is kept for the
same text and hotstrings.

Gates: `npm run test:shortcut-typing` replays
`common/tests/corpus/layout_analysis/shortcut_typing_vectors.json` (accents,
’ and ', capitals, punctuation and end characters, word boundaries, a
disabled section, a personal hotstring, a folded case, a key token), checks
that only the enabled sections and the personal hotstrings are used, a seeded
property test and a 40,000-character slice of Swann with every section
expanding back to the text, the magic key rule, and that the generated
catalogue is current, and the shared option (`shortcut_option.js`: the host or
the ticked sections, the refusals, the cache, each layout's presses saved and
a layout without its magic key character left out);
`tools/test/browser/studio-controls.cjs` drives the option in Chromium on a
pasted text in the Comparer (`plus-typing`, with each layout's presses saved),
on a built-in text in the editor's panel (`panel-plus-typing`) and on a pasted
text in the Optimizer, « My typing » refused (`optimizer-plus-typing`).

### Text modes

« Text typed » (`#la-text-mode`, saved as `textMode`; maintainer, 2026-11-17)
chooses which text each layout types. It sits under the corpus picker and is
shown on « My typing » only (maintainer, 2026-11-18): on any other corpus it
means nothing, so it is hidden and not applied (the layouts type that corpus's
one text and no « + » box is listed), while the saved choice is kept for « My
typing »:

- **Keys typed** (`typed`, the default, « Ma frappe » as it was): every layout
  types the raw text, the keys the fingers pressed, hotstring abbreviations
  included.
- **Final text** (`final`): every layout types the text after the hotstring
  expansions and the AI completions, the text the user wanted.
- **Final text, keys typed for « + »** (`mixed`): every layout types the final
  text, and each layout ticked « + » in the list (`.la-plus`, saved as `plus`)
  also ranks as « <name>+ » (id `<id>+`), typing the keys typed with the
  Ergopti+ hotstrings: QWERTY against QWERTY+, Optimot against Optimot+, in one
  ranking. The « + » box is its own tick, so a layout can rank with, without or
  beside its « + » twin. Both kinds rank together (`E.rank`, incomplete layouts
  last), and the details, the key pair matrix and the other analyzers' scores
  of a « + » layout are measured on the keys typed (`onResults` gives each
  result's tables through `tablesOf`).

Only a corpus of two texts tells them apart: « My typing » since schema 2 of
the keystats payload (keys typed at the top level, the final text under
`final`; [Keystats input](#keystats-input)), which every host sends (the
Windows reader and the shared Lua projection of macOS and Linux,
`studio_ngrams.json`). A read of one text (schema 1) grays the choice and the
« + » boxes with the reason; a built-in corpus, a pasted text or a file hides
them, and every layout types that text. The raw text of a built-in corpus is
not derived from its tables, because that is not sound at n-gram level: an
abbreviation replaces whole words and their spaces, and a character trigram
table does not say where a word starts or ends. A text is rewritten instead,
by « Typed with the Ergopti+ shortcuts » below. The final text of « My typing »
still counts the abbreviation a hotstring erased: the store keeps each
token's sources, not its erasures. `corpus_files.js` owns the modes
(`TEXT_MODES`) and `plainTables(tables, mode)`, the text the layouts not ticked
« + » type; the editor's panel follows the Comparer's mode for « My typing »
(the « + » layouts are the Comparer's alone).

The Comparer mounts into an element:
`LAYOUT_ANALYSIS_COMPARER.mount(root, {host?, reportHeight?})` fills `root`
from the markup in `comparer_page.js` and returns `{setCorpus, addLayouts,
onResults}`. A second mount throws.

- The site's `index.html` holds only `<main id="layout-analysis">`, which the
  script mounts by itself with `reportHeight`.
- The app's Studio window (`layout_editor_window/index.html`) loads the same
  scripts and mounts the Comparer into its « Comparer » tab.
- Keystats tables sent before the mount are kept and applied when it happens.

« Doigté » (`fingering_editor.js`, global `LAYOUT_ANALYSIS_FINGERING`, styled
by `fingering_editor.css`) edits the fingering profile under the Comparer's
weights and in the layout editor's analysis panel. It draws a key map colored by
finger, with the home keys marked; the user clicks a key, then picks its
finger or makes it that finger's home key. It also has a base fingering
(standard or angle mod), reset, and JSON export and import.

- Each keyboard model (ISO, ANSI, ortholinear, each split board) has its own
  profile: `current(keyboard)` is the one every analysis on that keyboard
  passes (the Comparer, the editor's panel and the other analyzers' scores),
  null for the keyboard's defaults; reset, export and import act on the
  keyboard shown. `onChange(listener)` tells them which keyboard changed.
- What is stored is `{version: 2, profiles: {<keyboard>: profile}}`; the single
  profile of version 1 is not carried over (decided by the agent, to review by
  the maintainer).
- An edit the engine refuses is not applied, and the page shows the reason.
- The profile is kept by the host when it offers `store.loadProfile()` and
  `store.saveProfile(stored)` (promises). Otherwise it goes to
  localStorage, and another page of the same site follows it through the
  `storage` event.

The host `store` contract:

- `list()` resolves to the saved layouts.
- `save(layout)` resolves once the layout is stored.
- `remove(id)` resolves once it is deleted. No control calls it yet.

A layout is the library shape, JSON as given: `{id, name, origin: 'user',
source: <file name>, rows, dead, command, fingering, language, authors, url,
licence}`. Its id is `user_<slug>`, or `user_<slug>_<n>` when that id is
taken. The host stores and returns layouts unchanged and keys them by `id`.

Framed by the site (`/studio/comparer`, owned by the site routes), the page
needs no bridge: it uses relative URLs only, honors `?lang=<code>` (French by
default), makes no request outside the site and posts
`{type: 'ergopti-layout-analysis:height', height}` to its parent on load and on
every resize so the frame fits its content.

Every metric, every weight, the fingering, the ideal finger load and the
shortcut table have an « i » button. Its popover gives a localized explanation
(`layout_analysis.info.<item>`) and links the references of `sources.json`; a
reference not yet re-read is marked « link to verify ». The codegen refuses a
metric without references, an unknown or unused reference, and a repository
document or heading that does not exist. A host that opens links itself (the
app's browser) defines `LAYOUT_ANALYSIS_HOST.openLink(url)`; otherwise links
open in a new tab.

The ideal finger load is editable under the weights: eight targets, their
total shown, analyzed again once they sum to 100 %, « restore the defaults ».
The codegen refuses a default that breaks the maintainer's rule (each hand at
50 %, index ≥ middle ≥ ring ≥ pinky, pinkies under 8 %); an edited load keeps
the order, which the engine enforces, while its hand shares and pinkies are the
user's choice.

The shortcut table (each letter's usefulness and each key's ease) and the
compact form factors' weights are editable below it the same way: every change
is checked by the engine as a whole, a refused one marks the inputs and says
why, and each has « restore the defaults ».

Weights, ideal finger load, shortcut table, form factor weights, selection, corpus and keyboard are remembered in `localStorage` when
the browser allows it; nothing is sent anywhere.

`score_settings.js` (global `LAYOUT_ANALYSIS_SCORE_SETTINGS`) is the one
reading of those score settings: `parse(saved)` checks each the way the
Comparer loads them, `analysisOptions(keyboard)` adds the keyboard's
fingering profile, `customised(keyboard)` says which differ from the
defaults, and `onChange(listener)` follows the Comparer's save (`notify()`
on the same page, the `storage` event from another frame) and the fingering
editor. The Comparer, the editor's analysis panel and the optimizer score
with it, so a weight changed in the Comparer changes the optimizer's
objective; no other page keeps weights of its own.

## Editor analysis panel

`packages/analysis/analyzer/src/web/analysis_panel.js` (global `LAYOUT_ANALYSIS_PANEL`)
is the live analysis beside the « Éditer » board. `create()` returns
`{node, update(doc), onHeat(listener), addSection(draw)}`. The editor page appends `node` to its
board row on every render and calls `update(doc())` afterwards. A page that
does not load the panel's scripts gets no panel.

- The edited source becomes the engine's layout through the same path as the
  registry layouts: `LayoutSourceIO.keylayoutFile(doc, 'iso')`, then
  `LayoutComposer.parseSource`, then `LayoutComposer.libraryLayout`
  (`layoutFromEditorDoc`). A document the compiler refuses shows the refusal's
  code instead of a score.
- Each edit is analyzed 150 ms after the last change. In Chromium the
  conversion takes about 0.3 ms and the analysis about 5 ms.
- The headline and the editor's chip show the layout's mark ([Mark](#mark)),
  and its change since the last edit in marks (each 1 % of QWERTY's cost).
- The library is ranked once per corpus, keyboard, weights and ideal finger
  load. The rank is « N of library + 1 », counted by the engine's
  `rankOrder`: an incomplete edited layout ranks after every complete one,
  and the panel says which required characters it lacks. « Rank among » (`#la-panel-rank`,
  saved with the corpus) ranks it instead among the library and imported
  layouts ticked in « Comparer » (its saved selection); with none ticked, a
  note says so and the rank is 1 of 1.
- The finger load is each finger's share of the non-thumb presses
  (`fingerShares`) with a mark at its ideal load (`idealLoad`), the two sides
  of `finger_imbalance`.
- The panel reads the weights, ideal finger load, shortcut table and form
  factor weights the Comparer saved (key
  `LAYOUT_ANALYSIS_FILES.SETTINGS_KEY`), so both pages score alike.
- Corpus and keyboard are its own choices. « Ma frappe » arrives through the
  app's `studio-ngrams` event and becomes the default corpus.
- It lists the main metrics with « i » buttons (the distinct characters, the
  coverage and simplicity bonuses among them) and the change the last edit
  made (green better, red worse), a « typed via » line (the share typed
  otherwise than the cheapest way alone, and the three most frequent
  characters concerned with their ways), then the finger load.
- Then every analyzer's score (`LAYOUT_ANALYSER_SCORES.score`, see
  [analyser-scores.md](analyser-scores.md)): the official score is drawn with
  the analysis, the score with the user's finger model on the next tick, so
  the panel paints first. An analysis started since drops the late half.
  Each row has the analyzer's « i » button (`analyser.<id>`); an analyzer
  without a score shows its headline statistics. About 50 ms per half in
  Node for the 11 analyzers.
- `addSection(draw)` adds a view drawn after each analysis with
  `(container, {layout, tables, keyboard, result})`.
- « Key colours » (`#la-panel-heat`, saved with the corpus and keyboard): the
  global score (the default, `keyScoreCost` with the Comparer's weights), the
  presses, or one metric of `KEY_COST_METRICS`. The edited layout is analyzed
  with `keyGroups: true`, and `onHeat(listener)` receives after each analysis
  `{metric, values: {code: value}, max, titles: {code: text}}`, or `null` when
  the colors are « None », the panel is folded or the layout cannot be
  analyzed. The editor colors its board's keys from green (0) to red (the
  key that costs the most) and adds the title to each key's tooltip: the
  key's part of the metric and its worst pairs or trigrams, written with the
  characters on those keys, or for the global score the points it loses and
  the three metrics that cost the most. Every edit re-analyses and recolors
  (150 ms after the last change), on the site and in the app, which load the
  same panel.

The built-in corpus scripts load through `LAYOUT_ANALYSIS_FILES.builtinTables`,
relative to `corpus_files.js`, from any page folder. The « i » popovers
(`info_popover.js`, `info_popover.css`) are shared by both pages.

## Performance

The library (115 layouts when measured, 165 since the KLA import) on a 2.5 MB
French corpus took about 0.3 s from prepared tables in Node, before the ways
of typing (below); the gate holds it under 13 ms per layout (1.5 s for 115
layouts) on the fastest of up to three runs, one run following the machine's
load and the JIT warming up. A page computes the
tables of a corpus once (`prepareNgrams`) and keeps them under `hashText` of
the text; built-in corpora can ship their tables pre-computed.

The ways of typing cost nothing measurable on a layout whose corpus
characters each have one way (the walk is the plain one); on a layout with
choices only the n-grams holding a character with several ways go through
the choice (`partition`, cached per table), each pair's context costs are
computed once, and the compact form factors use a reachability pass instead of
a full compile. Measured on Nemolivier, Node 22, on a loaded Windows laptop
(minimum of 7, warm), against the engine before (b9ea9b50e8): QWERTY
9.2 → 10.0 ms, AZERTY 8.9 → 9.6 ms, bépo 133 → 99 ms (the reachability pass),
Ergo-L 38 → 60 ms, Ergopti 24 → 49 ms, the library 1.38 → 1.69 s.
`scoreSession` keeps its partial walk for layouts without choices (AZERTY,
the optimizer's default start: about 100 → 94 trials per second on Swann);
a layout with choices is planned from the current plan, re-deciding only the
contexts a changed token reaches, and walks only what changed
([layout-optimizer.md](../../optimizer/docs/layout-optimizer.md), « Speed »: Ergopti 22.7 → 35.1,
Ergo-L 16.7 → 23.0, bépo 8.7 → 15.1 trials per second). compileWays skips a
dead-key rule whose prefix and tail lists did not change since its last pass.

The walks then got their speed back without moving any value
(`library_golden.json` pins every metric of every library layout on both
French corpora; the gate compares them). The Node tests run the engine in a vm
context, where each read of a global costs about a thousand times a local one:
the built-ins are locals of the module (of `analyser_scores.js` too). A
prepared table carries its tokens as ids and its counts as typed arrays
(`tableIds`); with whole counts, the pairs and triples of each step are summed
per key n-gram and passed to the visitor once, in the order they first came,
so its integer sums and map orders are those of the n-gram-by-n-gram walk (a
chord table, with fractional counts, is walked entry by entry).
`trigramPoints` (the context choice) and the trigram rule (`tripleKind`) are
memoized per board, forms that take away the same keys share one reachability
pass, and the dead-key compile builds a chained way in full only once `offer`
keeps it. Measured warm, 165 layouts, on a heavily loaded PC: the library
2.5 → 1.0 s of CPU (fastest wall time 3.2 → 1.2 s), QWERTY 12 → 6 ms, bépo
86 → 48 ms, Ergo-L 62 → 30 ms, Ergopti 52 → 28 ms; optimizer trials per second
QWERTY 106 → 142, bépo 19 → 23, Ergo-L 25 → 32, Ergopti 25 → 30.

A trial compiles from the current layout (`compileCoreFrom`): the
characters, dead states and texts of the changed cells and of the changed
states' rules are compiled again, then every output of a rule that reads one
of them, through every chain; the other lists are shared. A list is the best
`MAX_WAYS` of candidates built from strictly cheaper ways, so a list whose
inputs are the same is the same. Two ways on the same keys can come from two
chains (bépo's « crochet, then ê » and « circonflexe-crochet, then e »), and
a whole compile keeps the one it offers first: the session's first compile
notes when each way was offered (pass, rule, prefix, tail), the partial one
gives each offer the time a whole compile would, keeps the earlier of two
such ways, and leaves out what a whole compile would offer after its last
pass. The result is the whole compile's, list for list, labels included (the
property test compares them on every trial; a scratch run over the 165
layouts of the library, 31 000 random swaps, found no difference), and
`analyse()` is unchanged (byte-identical on the library).

The plan from the current plan works on ids (`planContext`): a context
model per partition (`contextModel`: the touchTri and touchBi entries as id
columns, every pair they hold as a pair id, compressed per-pair and
per-token entry lists) and a plan state of typed arrays (skipgram tallies,
picks, edge choices, distributions and shares per pair and per token). A
trial copies the current state into the spare one
and computes again only what a token whose ways changed can reach, with
insertion-ordered id sets in place of string-keyed Sets and Maps, in the
same order as from nothing: the plan is the same to the last bit (the
property test compares each trial's counts per way with `analyse()`'s; a
scratch run of 16,500 random swaps over the library compared every typed
state with a plan made from nothing). Only the last trial's plan stays
whole, so a session refuses to report an earlier trial's plan and scores
an earlier trial again when it is committed. A partial compile names the
characters it compiled again: `finishWaysFrom` takes their lists into the
previous finished maps and carries the accent rule's counts over
(simplicity), and a joined way is filled in only once it may be kept.
`compact_fit` follows the dead-key rules on ids (`reachGraph`). Every
value is unchanged (golden gap 0).

## Decided by the agent, to review by the maintainer

The maintainer settled the space bar thumb, Digit6, the weights, the ideal
finger load and the shortcut letters on 2026-11-14. Still to review: the ISO
key left of Z, the shortcut key ease, the reference character set, the scissor rule (the Keyboard Layouts Doc's « the finger that
prefers being higher is not ») and the default weights; see the study's last
section.

Decided by the agent on 2026-11-17, to review by the maintainer, for the text
modes: the keys typed stay the default mode (today's « Ma frappe »); the « + »
box is a tick of its own beside the layout's, so a « + » twin can rank with
or without its plain layout; a built-in corpus has one text (the hotstring
catalogue is not applied to n-gram tables, above); the editor's panel follows
the Comparer's mode; a « + » name may repeat a library name (« Ergopti » ticked
« + » ranks as « Ergopti+ », the name of the registry's Ergopti+ layout).

Decided by the agent on 2026-11-19, to review by the maintainer, for the
thumb keys ([Model](#model)): their codes (the JIS NonConvert, Convert and
KanaMode), one for the left thumb and two for the right as on JIS; their
places on each split board; NonConvert and Convert as rest keys (0 mm of
travel) and KanaMode measured from the nearest rest, which the maintainer
confirmed on 2026-11-19 with the thumb letters' pairs and the thumb SFB
([Model](#model)); the thumb-letter files taken without the symbols of their
unread outer keys.

Decided by the agent on 2026-11-17, to review by the maintainer: `row_jump`
(two rows or more, logical rows) was shown but not scored, until the
maintainer's decision of 2026-11-21 counted it on different fingers only and
weighed it ([Graded costs](#graded-costs)); a word's effort is measured on its lower-case
form with the score's own weights, typed alone (no space around it); a word
table keeps 1,000 words.

Decided by the agent on 2026-11-19, to review by the maintainer, for the
analyzer study's ideas (report section 10): the skipgram half of
`sfb_distance` is 0.5 (genkey's and Oxeylyzer's discount of gap 1 under an
SFB); `pinky_ring` counts the same row too (Oxeylyzer); the relative view
was a difference to AZERTY on French and QWERTY otherwise (QWERTY on every
corpus since 2026-11-23). Floors are read from `score_weights.json`, and the
Comparer's score settings and their file (`ergopti-score-settings`, version 3) edit each one. Measured on 2026-11-24 over the 783 library layouts (ISO
board): `pinky_ring` ranks them unlike `half_scissors` (Spearman 0.03 on
Swann, 0.07 on the English Wikipedia articles; 0.05 and 0.09 against both
scissors kinds), from 0.02 % to 11.6 % of the bigrams (mean 3.2 %) on Swann.
The maintainer weighed `pinky_ring` 0.14 on 2026-11-24, Oxeylyzer's ratio
of its pinky–ring weight to its SFB weight (0.2 to 7) beside `sfb` 5, and
kept every floor at 0 ([Global score](#global-score)).

Decided by the agent on 2026-11-18, to review by the maintainer, for the
Comparer's sub-tabs: the tab order and names; the overview's nine leader
metrics; the filters folded under 720 px; the heat maps' scale leaving the
space bar out (drawn at its darkest, the legend reading « ≥ »); the stacked
figures writing the home row's share beside the row usage and nothing beside
the trigram classes; the corpus kinds (`literature`, `encyclopedia`, `news`,
`sentences`, `words`, `code`) and the Leipzig sentence samples filed as
encyclopedia or news by their source.

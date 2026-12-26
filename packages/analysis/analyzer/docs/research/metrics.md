<!-- packages/analysis/analyzer/docs/research/metrics.md -->

# Layout metrics across analysers

How each layout analyser defines the metrics layout designers quote, where
the definitions disagree, how the Ergopti analyser (`analysis_engine.js`,
defined in `packages/analysis/analyzer/docs/layout-analysis.md`) answers each disagreement, and
which metrics it still lacks. The tool-by-tool detail, read from each tool's
source code at a pinned commit, is in [\_tool-survey.md](_tool-survey.md); the
earlier study that reproduced the tools' scores inside the Lab is
`packages/analysis/analyzer/docs/layout-analysers/report.md`. Every external fact below is cited;
« engine » statements are read from our own code and tests.

## Summary

- No two tools share one definition of SFB: they agree that a same-key repeat
  is not an SFB, but divide by different totals (bigrams without the space,
  characters with it, keystrokes, digram windows), so the same layout on the
  same text reads 1.53 % in cmini and 1.20 % in genkey [S][3][4].
- The largest real disagreements are scissors (four finger-pair rules), the
  lateral stretch (column thresholds or « any inner-column key »), what a roll
  is (a bigram or a trigram pattern) and how far skipgrams reach (gap 1 only,
  or gaps up to 10 with a decay) [S][1][3][4][7][8].
- The engine follows the Keyboard Layouts Doc for its definitions, measures
  every layer, dead key and modifier, and shares every bigram and trigram
  metric over the key n-grams without the space [engine]. Its main gaps are
  longer skipgrams, a fixed effort grid model and the trigram sub-classes some
  tools print (onehand, alternation with a same-finger end).
- The new metamorphic test (`tools/test/test-layout-analysis-properties.cjs`)
  found two documentation points and one modelling limit, listed under
  « Findings of the property tests ».

## Normalisation: what a percentage is a share of

| Tool            | Bigram metrics divide by                           | Space                      | Case and Shift              |
| --------------- | -------------------------------------------------- | -------------------------- | --------------------------- |
| Oxeylyzer       | bigrams without space, repeats kept [1]            | dropped, skipgrams bridge  | a shift symbol inserted [1] |
| Oxeylyzer 2     | characters, space included [3]                     | a key in default data [3]  | not modelled [3]            |
| genkey          | keystrokes on layout keys [4]                      | breaks n-grams [4]         | lower-cased [4]             |
| cmini           | bigrams of its corpus, unknown characters kept [7] | breaks n-grams [7]         | lower-cased [7]             |
| Ergo-L analyser | every digram window, untypable ones included [9]   | breaks n-grams [9]         | lower-cased, digits dropped |
| carpalx         | triads of letters [10]                             | removed, words joined [10] | not modelled                |
| Ergopti engine  | key bigrams without a space key [engine]           | breaks n-grams [engine]    | Shift and AltGr pressed     |

Consequences:

- A published number is reproducible only with the same tool, commit, corpus
  file and fingering. The survey's re-implementations reproduce genkey on the
  MonkeyRacer text within 0.005 points of the AKL doc's table [S][8].
- An untypable character dilutes a share in cmini and Ergo-L (it stays in the
  denominator) and does not in our engine, where it counts in `unsupported`
  only. On the Ergo-L analyser's own en+fr tables, this is most of the gap
  between our QWERTY SFB (6.31 %) and its published 6.17 % (the test bounds
  the gap; see below) [engine][9].
- cmini's French figures are low for every layout because accented letters
  missing from its layout files stay in the denominator [S][7].

## Metric by metric

### Same-finger bigram (SFB)

- **Common core.** Two consecutive keys on one finger, different keys; a
  repeat is not an SFB in Oxeylyzer, genkey, cmini, km_metrics, Ergo-L,
  Dickens' optimiser and the Halmak generator [S].
- **Exceptions.** genkey's « finger speed » includes repeats at a near-zero
  cost; carpalx scores a key repeat as its own path class; the Layouts Wiki
  prints a « same finger » total that includes repeats [S][4][10][11].
- **Distance weighting.** genkey and Oxeylyzer weigh an SFB by its travel and
  the finger's strength (finger speed) [1][4].
- **Engine.** `sfb` (different keys), `repeat` (same key, shown, not scored)
  and `sfb_distance` (travel × finger factor, weight 0 by default). The
  oracle check re-counts SFB, repeat and hand change from the plain
  definition to floating point [engine].

### Same-finger skipgram (SFS, DSFB)

- **Definitions.** Oxeylyzer: gap 1 for its Dsfb, (1/7)^k decay up to gap 3 in
  finger speed. genkey: gaps 1 to 10 weighted 1/2^(gap−1), summed into DSFB.
  cmini: gap 1 from trigrams, the middle key on another finger, and a letter
  repeat (`eve`) removes the trigram. Ergo-L: gap 1, any middle key [S][1][4]
  [7][9].
- **Engine.** `sfs`: first and third keys of a key trigram on one finger,
  different keys, any middle key (Ergo-L's choice) [engine].
- **Gap.** No gap 2 or more: the corpus format holds uni-, bi- and trigrams
  only (already noted in the analyser study, section 10, item 6).

### Lateral stretch bigram (LSB)

- **Definitions.** Oxeylyzer: index and middle at ≥ 1.5 key widths. genkey:
  index–middle and pinky–ring at ≥ 2 columns. km_metrics: adjacent fingers at
  x ≥ 2. The doc: adjacent fingers ≥ 2U, ring–index ≥ 3.5U. Ergo-L: any bigram
  with an inner-column or out-of-block key [S][1][4][6][8][9].
- **Engine.** One hand, adjacent fingers, one key lateral (the index inner
  column, the pinky's outer keys): a key-class rule, not a distance rule, so
  it holds on every board [engine].

### Scissors

- **Definitions.** The doc counts only the « wrong » vertical order (the
  longer finger lower); keysolve counts every ring–middle pair; Oxeylyzer
  counts two-row pinky–ring and ring–middle pairs and middle–index pairs with
  the middle lower; Ergo-L counts any same-hand pair two rows apart and
  one-row pinky–ring pairs except pinky home with ring top. cmini and genkey
  have none [S][1][7][8][9].
- **Engine.** `scissors` (two rows or more, the longer finger lower) and
  `half_scissors` (one row), adjacent fingers, plus `pinky_ring` on any rows
  (Oxeylyzer's `pinky_ring_bigrams`) [engine].

### Rolls, onehands and alternation

- **Definitions.** In Oxeylyzer, cmini and genkey a « roll » is a trigram: two
  keys on one hand next to a hand change; km_metrics also excludes a
  same-finger step. Ergo-L's « roulements » and Dickens' rolls are bigrams,
  Dickens' only between adjacent fingers on one row. Oxeylyzer's « onehand »
  mixes inward and outward; cmini splits them [S][1][4][6][7][9][12].
- **Engine.** Bigram rolls (`roll_in`, `roll_out`), three-key one-hand rolls
  (`roll3_in`, `roll3_out`) and `alternation`; the trigram classes
  `roll_mixed` and `same_finger` complete the partition [engine]. The AKL
  « roll » (2 + 1 trigram) is not a metric of its own: it is part of
  `roll_mixed`.
- **Alternation with a same-finger end.** Our alternation keeps a trigram
  whose first and third keys share a finger (left-right-left on one left
  finger); cmini and Oxeylyzer print those apart (« sfs alt », « alt-sfs »)
  [S][1][7]. The property test pins our choice.

### Redirects

- **Definitions.** A one-hand trigram that changes direction; « bad » when no
  index takes part, in Oxeylyzer, cmini, Ergo-L and the doc. Oxeylyzer also
  calls a redirect through the middle finger bad, cmini one with a thumb;
  genkey and Oxeylyzer 2 have no bad class [S][1][3][4][7][8][9].
- **Engine.** `redirect` and `redirect_bad` (no index), the bad ones counted in
  both [engine].

### Effort, distance and finger load

- **Effort grids.** carpalx sums a base effort per key, a penalty by row,
  finger and hand, and a stroke-path term over letter triads [10]. BEAKL,
  Colemak Mod-DH and Workman publish per-key effort grids (see
  [beakl.md](../../../../layout/layouts/docs/research/beakl.md), [colemak-dh.md](../../../../layout/layouts/docs/research/colemak-dh.md),
  [workman.md](../../../../layout/layouts/docs/research/workman.md)). The Halmak generator ranks layouts by the
  characters typed within a fixed effort budget [S][13].
- **Distance.** Euclidean in current Oxeylyzer and km_metrics; 1.4·dx² + dy²
  without a square root in genkey; fixed grids in carpalx, Dickens and Halmak
  [S][1][4][6].
- **Engine.** `distance` (mm per character from each finger's home key,
  modifiers included, on the board's real geometry), `finger_imbalance`
  against an ideal load, `hand_imbalance`, `pinky_load`, `home_row` and the
  other rows [engine]. No per-key effort grid.

### Row awareness

cmini types by finger only, so Colemak and Colemak-DH read the same and it has
no scissor statistic [S][7]. The engine places every key on its board's
geometry (ISO, ANSI, ortho, angle mod, compact formats) [engine].

## What the engine lacks

Ranked by how often the tools and layout READMEs quote the metric (from the
survey and the layout files). Effort: S (a day), M (a week), L (more, or a
corpus format change).

| Metric                                         | Who reports it                                  | Effort | Note                                                                |
| ---------------------------------------------- | ----------------------------------------------- | ------ | ------------------------------------------------------------------- |
| Skipgrams of gap 2+ with a decay               | genkey, Oxeylyzer finger speed [1][4]           | L      | Needs skipgram tables in the corpus format.                         |
| Alternation with a same-finger end, apart      | cmini, Oxeylyzer [1][7]                         | S      | A sub-share of `alternation`; changes every golden value if added.  |
| AKL « roll » (2 + 1 trigram), in and out       | Oxeylyzer, cmini, genkey [1][4][7]              | S      | A sub-share of `roll_mixed`; makes AKL tables comparable.           |
| Per-key effort grid score                      | carpalx, BEAKL, Mod-DH, Workman [10][S]         | M      | A weighted press sum; needs the grids as data with their sources.   |
| Centre-column (index stretch) share            | Mod-DH, Workman ([colemak-dh.md], [workman.md]) | S      | Presses on Digit5/6, T/Y, G/H, B/N; a row-like statistic.           |
| SFB by finger                                  | Oxeylyzer, genkey [1][4]                        | S      | `keys` holds the parts; a finger total for the panel.               |
| Same-finger trigram (« sft ») and « sfr »      | cmini, a200 [7]                                 | S      | Present as `trigramClasses.same_finger` and `repeat`, not named so. |
| Bigram timing model from the user's own typing | Engram preferences, Semimak dexterity [S]       | L      | Keystats has the timings; a fitted per-pair cost.                   |

Metrics the engine has and most tools do not: dead keys and their chains,
Shift and AltGr usage, coverage, compact-board fit, left-hand shortcuts,
same-hand runs, row jumps, graded SFB and travel, thumb letters [engine].

## Findings of the property tests

`tools/test/test-layout-analysis-properties.cjs` (2026-12-21) holds:

- **Mirror.** On the ortholinear board, a 30-key layout and its left-right
  mirror measure the same on every metric but `shortcut_left`, with the hands
  swapped. On ISO only `distance` and `sfb_distance` move: the row stagger is
  not symmetric, so a mirrored layout travels differently.
- **Row swap.** Swapping the top and bottom rows leaves every finger-class
  metric unchanged (SFB, SFS, repeat, rolls, alternation, redirects, loads).
- **Reversal.** A text read backwards swaps inward and outward rolls and keeps
  every other bigram and trigram metric, except `hand_run`, which moves by
  0.9 % on Alice. `hand_run` reads a run's length from the bigram and trigram
  tables as a second-order chain, which is not symmetric in time; exact run
  lengths would need longer n-grams. The test bounds the move at 2 %.
- **Partitions.** SFB, repeat, hand change and the two rolls cover every key
  bigram exactly once; the six trigram classes every key trigram.
- **Oracle.** SFB, repeat, hand change and alternation equal a plain re-count
  of the doc's definitions on the same text. The re-count showed that the
  engine's `alternation` includes the trigrams whose ends share a finger,
  which the design document's wording (« no repeated finger ») left
  ambiguous; `packages/analysis/analyzer/docs/layout-analysis.md` now says so.
- **Published values.** On the Ergo-L analyser's en+fr tables, our QWERTY SFB
  (6.31) and repeat (2.68) stay within 0.3 and 0.25 points of its published
  6.17 and 2.55 [9]; the gap is the denominator difference above.

## Reference values for future tests

The survey lists the values a test could pin [S]. The ones whose corpus is a
downloadable file at a known commit:

- genkey 1.2 on MonkeyRacer (`mr.txt` in Oxeylyzer @5a85ca0, SHA-256 in the
  survey): Colemak SFB 1.198 / SFS 7.462, Graphite 0.707 / 5.181, Gallium
  0.644 / 5.149, Sturdy (angle) 0.656 / 5.566 [8].
- cmini @0db088e on its `monkeyracer` and `french` corpora: QWERTY 5.97,
  Colemak 1.53, Bépo 2.45, Optimot 1.29, Ergo-L 0.93 (SFB) [7].
- The Ergo-L analyser's English table: AZERTY 6.31, Bépo 3.01, Ergo-L 1.20,
  Dvorak 2.62, QWERTY 5.76 (SFU) [12].
- Lillian Malt's 1977 Brown-corpus home-row shares: Maltron 77.89 %, Dvorak
  73.31 %, QWERTY 43.62 % (see [maltron.md](../../../../layout/layouts/docs/research/maltron.md)).

None of these corpora is in the repository (the repository ships no
third-party corpus whose licence it has not checked); a test against them
belongs in the maintainer tool `tools/dev/measure/verify-analyser-scores.cjs`, which
already downloads or reads such inputs at run time, with the tolerance of
each tool's printed rounding.

## Sources

S. Layout analyzers and metric definitions: tool survey —
[\_tool-survey.md](_tool-survey.md) (written 2026-12-21; its 34 sources)

1. O-X-E-Y/oxeylyzer, commit 5a85ca0 —
   https://github.com/O-X-E-Y/oxeylyzer (accessed 2026-12-21)
2. Keyboard Layout Analyzers study, Ergopti repository —
   `packages/analysis/analyzer/docs/layout-analysers/report.md` (read 2026-12-21)
3. O-X-E-Y/oxeylyzer-2, commit 52b271a —
   https://github.com/O-X-E-Y/oxeylyzer-2 (accessed 2026-12-21)
4. semilin/genkey, commit f1f4173 — https://github.com/semilin/genkey
   (accessed 2026-12-21)
5. semilin/keymui — https://github.com/semilin/keymui (accessed 2026-12-21)
6. semilin/km_metrics, commit 090fd31 — https://github.com/semilin/km_metrics
   (accessed 2026-12-21)
7. Apsu/cmini, commit 0db088e — https://github.com/Apsu/cmini
   (accessed 2026-12-21)
8. Keyboard layouts doc, 3rd edition —
   https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
   (accessed 2026-12-21)
9. Nuclear-Squid/ergol, commit 03c6c7c, `layout-analyzer.js` —
   https://github.com/Nuclear-Squid/ergol (accessed 2026-12-21); its tables in
   `apps/ergoptia/src/_shared/tests/corpus/layout_analysis/analysers/`
10. carpalx, Typing effort model — https://mk.bcgsc.ca/carpalx/?typing_effort
    (accessed 2026-12-21)
11. Layouts Wiki — https://layouts.wiki/ (accessed 2026-12-21)
12. Ergo-L, presentation — https://ergol.org/presentation/
    (accessed 2026-12-21)
13. MadRabbit/keyboard-genetics — https://github.com/MadRabbit/keyboard-genetics
    (accessed 2026-12-21)

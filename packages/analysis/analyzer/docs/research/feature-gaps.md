<!-- packages/analysis/analyzer/docs/research/feature-gaps.md -->

# Analyser, Lab and trainer features others have and we lack

What the layout research of this folder found in other tools and layout
projects that Ergopti's analyser, Lab and typing trainer (Ergotype) do not
offer, ranked by value to the project. It builds on, and does not repeat, three
earlier studies: the analyser study
(`packages/analysis/analyzer/docs/layout-analysers/report.md`, section 10 « Ideas from the other
analysers »), the UX study (`packages/analysis/analyzer/docs/layout-analysers/ux-study.md`,
section 7 « Top 15 ») and the trainer review
(`apps/ergotype/docs/competitor-review.md`). An item those studies already
hold is named once with a pointer, never re-ranked here.

Effort: **S** about a day, **M** about a week, **L** longer or a format
change. Priority: **P1** closes a gap that makes our numbers hard to compare
or trust, **P2** adopts a tool's best idea, **P3** polish.

Every « we lack » statement was checked on 2026-12-21 against the engine
(`packages/analysis/analyzer/src/common/analysis_engine.js`), its design
document (`packages/analysis/analyzer/docs/layout-analysis.md`) and the trainer engine
(`packages/features/ergotype-engine/src/common/engine/`).

## Summary

| #   | Feature                                                     | Area     | Seen in                               | Priority | Effort |
| --- | ----------------------------------------------------------- | -------- | ------------------------------------- | -------- | ------ |
| 1   | AKL-comparable view (their denominators and classes)        | Analyser | cmini, genkey, Oxeylyzer [S]          | P1       | M      |
| 2   | Reference reproductions of published tables in the tool     | Analyser | AKL doc, cmini [S]                    | P1       | S      |
| 3   | Skipgrams of gap 2+ with a decay                            | Analyser | genkey, Oxeylyzer [S]                 | P1       | L      |
| 4   | AKL trigram sub-classes (2 + 1 roll, alternation-SFS)       | Analyser | cmini, Oxeylyzer [S]                  | P2       | S      |
| 5   | Per-key effort grid models (BEAKL, Mod-DH, carpalx)         | Analyser | BEAKL, Mod-DH, carpalx [1][2][3]      | P2       | M      |
| 6   | Centre-column and per-finger SFB statistics                 | Analyser | Mod-DH, Workman, Oxeylyzer [2][4][S]  | P2       | S      |
| 7   | Finger-column pair table (column composition)               | Lab      | Recurva, Gallium [5][6]               | P2       | S      |
| 8   | Personal bigram cost from the user's own timings            | Analyser | Engram, Semimak, MTGAP [7][8][9]      | P2       | L      |
| 9   | Layout design log beside each library layout                | Lab      | Canary, Graphite, Recurva [10][11][5] | P2       | M      |
| 10  | Downloadable pinned reference corpora                       | Corpus   | genkey, cmini, Ergo-L [S]             | P2       | M      |
| 11  | Weak-pair drills from the layout's own analysis             | Ergotype | Keybr, ngram-type [T]                 | P2       | M      |
| 12  | Migration drills from the user's current layout             | Ergotype | Colemak Mod-DH, Workman learners [T]  | P3       | M      |
| 13  | French typography corpus mode (no-break spaces, guillemets) | Corpus   | bépo, Ergo-L [12][13]                 | P3       | S      |
| 14  | Combo and adaptive-key modelling                            | Analyser | Hands Down [14]                       | P3       | M      |

## Analyser

### 1. AKL-comparable view — P1, M

- **What.** A table that shows a layout's SFB, SFS, rolls, alternation and
  redirects with one chosen tool's denominator and classes (cmini's, genkey's
  or Oxeylyzer's), beside our own definitions.
- **Why.** The same layout on the same text reads 1.53 % SFB in cmini and
  1.20 % in genkey; designers quote these tools' numbers in their READMEs, so
  our figures look « wrong » until the reader knows the denominator [S].
- **Have.** The Lab already shows each analyser's own score beside ours
  (`analyser_scores.js`, packages/analysis/analyzer/docs/analyser-scores.md) and reproduces cmini
  and a200 to floating point. The gap is the metric-by-metric view on the
  layout page, not the computation.

### 2. Published reference tables, reproduced — P1, S

- **What.** Extend the maintainer tool `tools/dev/measure/verify-analyser-scores.cjs`
  with the published tables the survey found reproducible: genkey on
  MonkeyRacer (AKL doc), the Ergo-L English table, Malt's 1977 home-row shares
  [S][15].
- **Why.** These catch a definition drift against numbers the community
  already trusts. The in-repo gate added on 2026-12-21
  (`tools/test/test-layout-analysis-properties.cjs`) covers what needs no
  third-party corpus.

### 3. Longer skipgrams — P1, L

Already ranked in the analyser study (section 10, item 6): it needs skipgram
tables in the corpus format. The layout research adds weight to it: Semimak,
APT, Recurva and Focal all publish « DSFB » figures that include gaps above 1
under genkey (see [semimak.md](../../../../layout/layouts/docs/research/semimak.md), [aptv3.md](../../../../layout/layouts/docs/research/aptv3.md),
[recurva.md](../../../../layout/layouts/docs/research/recurva.md), [focal.md](../../../../layout/layouts/docs/research/focal.md)).

### 4. AKL trigram sub-classes — P2, S

- **What.** Two shown-not-scored shares: the 2 + 1 roll (two keys on one hand
  beside a hand change, cmini's and Oxeylyzer's « roll ») split inward and
  outward, and the alternation whose ends share a finger (« alt-sfs »).
- **Why.** Our `alternation` includes the latter and our `roll_mixed` holds
  the former, so a reader cannot match a README's « rolls 45 % » [S]
  ([metrics.md](metrics.md)).
- **Cost.** A new metric changes every value of `library_golden.json`, which
  is recorded again with `--update-golden` in the same commit.

### 5. Per-key effort grid models — P2, M

- **What.** An « effort » metric: presses weighted by a per-key grid, with the
  published grids of BEAKL, Colemak Mod-DH, Workman and carpalx's base effort
  as data with their sources, selectable like the score presets.
- **Why.** Several layouts were designed against such a grid and their claims
  are stated in it (see [beakl.md](../../../../layout/layouts/docs/research/beakl.md), [colemak-dh.md](../../../../layout/layouts/docs/research/colemak-dh.md),
  [workman.md](../../../../layout/layouts/docs/research/workman.md)); Halmak's generator ranks only by effort [16].
  Our `distance` is a geometric proxy, not a grid.

### 6. Centre-column and per-finger SFB statistics — P2, S

- **What.** The share of presses on the index's inner column (Mod-DH's
  centre-column figure: 7.80 % against 14.78 %, see
  [colemak-dh.md](../../../../layout/layouts/docs/research/colemak-dh.md)), and SFB totalled per finger.
- **Have.** Each key's SFB part (`keys`) and the pinky and outer-column
  loads; the finger totals and the centre column are one sum away.

### 8. Personal bigram cost — P2, L

- **What.** Fit a cost per key pair from the user's own timings (keystats
  already records them on Windows, macOS and Linux) and score layouts with it.
- **Why.** Engram moved from hand-set penalties to measured preferences;
  Semimak's author found that dexterity weights measured on one person carried
  that person's hands into the layout; MTGAP checked its rolls against
  Amphetype timings [7][8][9]. A personal model must state that it is
  personal and fall back to nothing silently.

### 14. Combos and adaptive keys — P3, M

Hands Down removes residual SFBs with combos and Adaptive Keys (`AH` typed as
`AU`), and proposes French combos for accented letters [14]. The engine models
the layout's own repeat and magic keys (`context_key_usage`); combos (two keys
pressed together) are not modelled.

## Lab

### 7. Finger-column pair table — P2, S

- **What.** For a chosen set of letters, the SFB and SFS of every pair if they
  shared a finger, on the current corpus; the designer picks columns from it.
- **Why.** Recurva and Gallium were composed column by column from such tables
  [5][6]; a French corpus would give different columns (`qu`, `ou`, `ai`,
  accents). The engine's `bigramMatrix` gives the pairs of an existing layout,
  not of hypothetical columns.

### 9. Layout design log — P2, M

- **What.** Beside each library layout, its genesis and the alternatives its
  designer rejected, linked from the Comparer (this folder is the content).
- **Why.** Canary, Graphite and Recurva publish their rejected drafts and the
  reason for each choice [10][11][5]; the Lab shows numbers without that
  context. UX study item 13 (families folded to their best member) is a
  related view.

## Corpus

### 10. Pinned reference corpora — P2, M

The numbers designers quote come from MonkeyRacer, shai-iweb, cmini's
`french` and Ergo-L's `en`/`fr` texts [S]. Offering them as selectable corpora
(downloaded at run time, never stored until their licences are checked, as
the corpus register requires) would let a user reproduce a README's table in
the Lab.

### 13. French typography mode — P3, S

French sets a no-break space before `: ; ? !` and inside guillemets [12]; the
engine types a missing typographic character as its plain form and counts it
apart. A corpus switch that keeps or strips that typography would show how
much a layout's typographic keys cost, the question bépo and Ergo-L answer
differently [12][13].

## Ergotype

### 11. Weak-pair drills from the analysis — P2, M

- **What.** Drills built from the layout's own hardest pairs and words
  (`wordEfforts`, the worst SFB groups), weighted by corpus frequency.
- **Have.** Ergotype draws the language's most frequent bigrams and words,
  restricted to the keys of a row, hand or finger (`drills.js`); it does not
  read the analyser. The trainer review ranks Keybr's adaptive letters and
  ngram-type's n-gram drills highly [T].

### 12. Migration drills — P3, M

Drills on the letters that moved from the user's current layout, using the
engine's `layoutSimilarity` (characters moved, weighted by frequency). Colemak
and Workman learners follow such staged paths (see [colemak.md](../../../../layout/layouts/docs/research/colemak.md),
[workman.md](../../../../layout/layouts/docs/research/workman.md)).

## Sources

S. Layout analyzers and metric definitions: tool survey —
[\_tool-survey.md](_tool-survey.md) (written 2026-12-21)

T. Typing trainers review — `apps/ergotype/docs/competitor-review.md` (read
2026-12-21)

1. BEAKL — see [beakl.md](../../../../layout/layouts/docs/research/beakl.md) and its sources (accessed 2026-12-21)
2. Colemak Mod-DH, model — https://colemakmods.github.io/mod-dh/model.html
   (accessed 2026-12-21)
3. carpalx, Typing effort model — https://mk.bcgsc.ca/carpalx/?typing_effort
   (accessed 2026-12-21)
4. Workman — see [workman.md](../../../../layout/layouts/docs/research/workman.md) and its sources (accessed
   2026-12-21)
5. GalileoBlues/Recurva — https://github.com/GalileoBlues/Recurva (accessed
   2026-12-21)
6. GalileoBlues/Gallium — https://github.com/GalileoBlues/Gallium (accessed
   2026-12-21)
7. binarybottle/engram — https://github.com/binarybottle/engram (accessed
   2026-12-21)
8. semilin, Final reflection on Semimak —
   https://www.semilin.dev/blog/final-reflection-on-semimak (accessed
   2026-12-21)
9. michaeldickens/Typing — https://github.com/michaeldickens/Typing (accessed
   2026-12-21)
10. Canary — see [canary.md](../../../../layout/layouts/docs/research/canary.md) and its sources (accessed 2026-12-21)
11. rdavison/graphite-layout — https://github.com/rdavison/graphite-layout
    (accessed 2026-12-21)
12. bépo wiki — https://bepo.fr/wiki/Présentation (accessed 2026-12-21)
13. Ergo-L — https://ergol.org/ (accessed 2026-12-21)
14. Alan Reiser, Hands Down —
    https://sites.google.com/alanreiser.com/handsdown/home (accessed
    2026-12-21)
15. Lillian Malt, Keyboard design in the electronic era (1977), part 7 —
    https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf
    (accessed 2026-12-21)
16. MadRabbit/keyboard-genetics —
    https://github.com/MadRabbit/keyboard-genetics (accessed 2026-12-21)

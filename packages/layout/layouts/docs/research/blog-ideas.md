<!-- packages/layout/layouts/docs/research/blog-ideas.md -->

# Technical blog post ideas from the layout research

Ideas for the Learn/blog section, each with a working title, the question it
answers, an outline and its sources. Every fact named here is cited in the
research file it links to, with the URL and access date; the « Sources » line
of each idea names those files and the primary pages to read before writing.
Numbers measured by our own analyzer must be measured again on the pinned
corpus when the post is written, and labeled as ours. Where a post compares
layouts, give each designer's goals in their own terms before judging.

Access date of every URL below: 2026-12-21.

## 1. Why Ergopti puts E where it is

- **Question.** Why is `E`, the most frequent letter in French and English,
  off the index, and what did each earlier position cost?
- **Outline.** The home rows of bépo, Optimot and Ergopti side by side; the
  Optim7 snapshots and the step that moved `É` to the left ring finger; SFB,
  rolls and finger load of each candidate on the French and English corpora;
  what the analyzers miss (the v2.1 trade of SFBs for comfort).
- **Sources.** [ergopti.md](ergopti.md), [optimot.md](optimot.md),
  [bepo.md](bepo.md); `packages/layout/layouts/docs/history/layout_drafts/` (the Optim7 files).

## 2. SFB against effort: two ways to say « hard to type »

- **Question.** Why do layouts that win on one model (Halmak on carpalx-style
  effort, BEAKL on its effort grid) lose on same-finger bigrams, and the
  reverse?
- **Outline.** Carpalx's base, penalty and path; BEAKL's three grid
  revisions; Halmak's fitness that scores only effort-weighted travel; the
  AKL turn to SFB and SFS; a table of the same layouts on both models.
- **Sources.** [halmak.md](halmak.md), [beakl.md](beakl.md),
  [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md), https://mk.bcgsc.ca/carpalx/,
  https://github.com/MadRabbit/keyboard-genetics.

## 3. What French needs that English layouts ignore

- **Question.** Which French features (accents, `ç`, guillemets, the space
  before `: ; ? !`, apostrophe contractions, `qu`) break an English-tuned
  analyzer or layout?
- **Outline.** Character frequencies of a French corpus beyond a–z; how bépo,
  Optimot, Ergo-L and AFNOR reach the accents (direct, dead key, 1DFH); what
  a 30-key analyzer does with them (drops them); Semimak's contraction SFBs
  as the English parallel.
- **Sources.** [bepo.md](bepo.md), [ergo-l.md](ergo-l.md),
  [azerty-afnor.md](azerty-afnor.md), [semimak.md](semimak.md),
  https://bepo.fr/wiki/Fréquence_des_caractères.

## 4. Dead keys, 1DFH and direct accents: three answers to one problem

- **Question.** What does each way of reaching `é è à ê ç` cost in presses,
  same-finger moves and learning?
- **Outline.** Bépo's dead keys and AltGr; Optimot's multi-table `^` dead key;
  Ergo-L's single dead key (1DFH) and its compact-board argument; Ergopti's
  direct accents; our analyzer's dead-key and modifier usage on each.
- **Sources.** [bepo.md](bepo.md), [optimot.md](optimot.md),
  [ergo-l.md](ergo-l.md), https://optimot.fr/touches-mortes.html,
  https://ergol.org/.

## 5. The AFNOR 2019 standard: how a ministry optimised AZERTY

- **Question.** How was the 2019 French keyboard standard built, and why did
  it keep the AZERTY letters?
- **Outline.** The commission, the five-billion-character corpus, the timed
  key sequences, the integer program; familiarity as a weighted criterion;
  the bépo annex; what changed for a typist.
- **Sources.** [azerty-afnor.md](azerty-afnor.md),
  https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf,
  https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf.

## 6. Dvorak's claims, the Navy study and « The Fable of the Keys »

- **Question.** What does the evidence on Dvorak's speed claims show, and what
  should a layout project claim instead?
- **Outline.** The 1936 goals; the 1944 Navy study and its critics; Liebowitz
  and Margolis; why reproducible corpus metrics beat retraining anecdotes.
- **Sources.** [dvorak.md](dvorak.md).

## 7. Lillian Malt's 1977 tables: reproducing a forgotten benchmark

- **Question.** Can our analyzer reproduce Malt's Brown-corpus home-row shares
  for QWERTY, Dvorak and Maltron?
- **Outline.** The paper and its corpus; the thumb `E`; the tables; our
  numbers on the closest public corpus, with the gap explained.
- **Sources.** [maltron.md](maltron.md),
  https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf.

## 8. Same-finger skipgrams: the metric that came after SFB

- **Question.** Why did Semimak's author add SFS, and how much do skipgram
  gaps of 2 and 3 change a ranking?
- **Outline.** The definition; genkey's and Oxeylyzer's gap weights; our gap-1
  SFS; a ranking of the library with and without longer gaps.
- **Sources.** [semimak.md](semimak.md), [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md),
  https://www.semilin.dev/blog/semimak.

## 9. Scissors: one word, four definitions

- **Question.** Why does a layout's « scissors » figure differ by a factor of
  several between analyzers?
- **Outline.** Full and half scissors; the « longer finger lower » rule;
  pinky–ring pairs; Ergo-L's extended scissors; the same layout under each.
- **Sources.** [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md), [ergo-l.md](ergo-l.md).

## 10. Redirects and bad redirects: Sturdy as a case study

- **Question.** How did one definition (a bad redirect has no index) shape a
  generated layout?
- **Outline.** Trigram classes; the index rule; Sturdy's numbers; why a
  definition must be versioned with its score.
- **Sources.** [sturdy.md](sturdy.md), [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md),
  https://oxey.dev/layouts/sturdy/index.html.

## 11. Rolls or alternation? Dvorak, Malt and the AKL disagree

- **Question.** Is hand alternation or inward rolling faster, and what do the
  measurements say?
- **Outline.** Dvorak's alternation; Malt's measured inward rolls; MTGAP's
  Amphetype checks; modern roll-first layouts; Ergopti's « rolls without
  losing alternation ».
- **Sources.** [dvorak.md](dvorak.md), [maltron.md](maltron.md),
  [mtgap.md](mtgap.md), [ergopti.md](ergopti.md).

## 12. Why Colemak-DH moved D and H

- **Question.** What is wrong with the center column, and how does an effort
  model decide it?
- **Outline.** Colemak's migration constraint; the D/H criticism (Workman,
  then Mod-DH); the Mod-DH effort grid and its center-column figures; what it
  means for French consonants.
- **Sources.** [colemak.md](colemak.md), [colemak-dh.md](colemak-dh.md),
  [workman.md](workman.md), https://colemakmods.github.io/mod-dh/model.html.

## 13. Row stagger is not a bug: Canary, APT and the Angle Mod

- **Question.** Should a layout be designed for the staggered laptop keyboard
  or for ortho, and what does the Angle Mod change?
- **Outline.** Canary's stagger-aware placement; APT's angle variant; our
  mirror test, where ortho is symmetric and ISO is not; Ergopti on ISO.
- **Sources.** [canary.md](canary.md), [aptv3.md](aptv3.md),
  [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md).

## 14. Generated or hand-made? Halmak, Graphite and Gallium

- **Question.** How much of a modern layout comes from an optimizer, and
  where does hand work still win?
- **Outline.** Halmak's genetic search; Graphite's Oxeylyzer run and hand
  punctuation; Gallium's column method; what our Optimizer leaves to the
  designer.
- **Sources.** [halmak.md](halmak.md), [graphite.md](graphite.md),
  [gallium.md](gallium.md).

## 15. Column composition: designing by finger instead of by key

- **Question.** How do Recurva and Gallium pick which letters share a finger,
  and what would French columns look like?
- **Outline.** Pair SFB and SFS tables; Recurva's drafts; the same table on a
  French corpus (`qu`, `ou`, `ai`, accents).
- **Sources.** [recurva.md](recurva.md), [gallium.md](gallium.md).

## 16. Corpora decide layouts

- **Question.** How much does the corpus (books, Wikipedia, chat, code,
  monkeyracer quotes) move a ranking?
- **Outline.** The corpora behind published numbers and which are
  downloadable; our blends; one ranking on four corpora; contractions and
  rare words (Gallium's warning).
- **Sources.** [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md), [gallium.md](gallium.md),
  [semimak.md](semimak.md).

## 17. Reading a layout README critically

- **Question.** Which published numbers can a reader reproduce, and which
  cannot be checked at all?
- **Outline.** Colemak's statistics without a corpus; Halmak's « +134 % »;
  Focal's image tables; Graphite's per-bigram lists as a good model; a
  checklist (tool, version, corpus, definition).
- **Sources.** [colemak.md](colemak.md), [halmak.md](halmak.md),
  [focal.md](focal.md), [graphite.md](graphite.md).

## 18. Finger strength weights: whose hands are in the model?

- **Question.** What happens when finger weights are measured on one typist?
- **Outline.** Semimak's dexterity weights and its post-mortem; Workman's
  per-finger rules; BEAKL's pinky-light grid; our ideal finger load.
- **Sources.** [semimak.md](semimak.md), [workman.md](workman.md),
  [beakl.md](beakl.md), https://www.semilin.dev/blog/final-reflection-on-semimak.

## 19. Magic keys, adaptive keys and combos

- **Question.** Can keyboard logic remove the SFBs a letter layout leaves?
- **Outline.** Hands Down's Adaptive Keys and proposed French combos; Focal's
  `TH` combo idea; Ergopti's repeat and magic keys; what the analyzer counts.
- **Sources.** [hands-down.md](hands-down.md), [focal.md](focal.md),
  [ergopti.md](ergopti.md).

## 20. Thumbs that type letters

- **Question.** Why did Maltron put `E` on a thumb, and why do Hands Down
  variants put a letter there today?
- **Outline.** Malt's thumb `E`; Hands Down's thumb letters; Arensito's thumb
  design; what a thumb letter does to SFB and hand balance.
- **Sources.** [maltron.md](maltron.md), [hands-down.md](hands-down.md),
  [arensito.md](arensito.md).

## 21. Symbols for programmers: a layer is its own optimisation

- **Question.** How should brackets and operators be placed for code without
  hurting prose?
- **Outline.** Arensito's symbol layer and its « what comes next » rule;
  AFNOR's separate symbol optimization; Ergopti's AltGr layer; our code
  corpora.
- **Sources.** [arensito.md](arensito.md), [azerty-afnor.md](azerty-afnor.md),
  [ergopti.md](ergopti.md).

## 22. Shortcuts: keeping Ctrl+Z, X, C, V on the left

- **Question.** What does a layout give up to keep the shortcut letters where
  the hand expects them?
- **Outline.** Colemak's constraint; Halmak's moved `C`, `V`, `X`; Ergo-L's
  positional shortcuts; our `shortcut_left` metric.
- **Sources.** [colemak.md](colemak.md), [halmak.md](halmak.md),
  [ergo-l.md](ergo-l.md).

## 23. Engram: a layout from measured preferences

- **Question.** What changes when a layout is fitted to measured human
  preferences instead of hand-set penalties?
- **Outline.** Engram 2021 against 2025; the preference data and its claim of
  language independence; Engram-es; the small score spread with QWERTY.
- **Sources.** [engram.md](engram.md), https://github.com/binarybottle/engram.

## 24. Testing an analyser: mirrors, reversals and published values

- **Question.** How do we know our metric code is right?
- **Outline.** Hand-computed vectors; the metamorphic checks (a mirrored
  layout, a reversed text, a row swap); reproductions of other tools; why the
  `hand_run` chain is not time-symmetric.
- **Sources.** [metrics.md](../../../../analysis/analyzer/docs/research/metrics.md),
  `tools/test/test-layout-analysis-properties.cjs`,
  `packages/analysis/analyzer/docs/layout-analysers/report.md`.

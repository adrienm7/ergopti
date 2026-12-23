---
type: post
slug: how-we-measure-sfb
locale: en
title: How Ergopti's analyzer counts same-finger bigrams and skipgrams
summary: Ergopti's analyzer turns a text into counts of letters, pairs and triples once, then maps them onto each layout's keys. A pair typed by one finger on two different keys is a same-finger bigram. Dead keys count as presses, held modifiers do not. Other tools use other rules, so their numbers differ.
description: How Ergopti's analyzer counts same-finger bigrams and skipgrams, how dead keys and modifiers count, and why other analyzers give different numbers.
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - same-finger-travel
  - same-key-repeat
  - corpus
  - n-gram
related:
  - post:how-ergopti-scores-a-layout
  - post:why-ergopti-puts-e-where-it-is
  - article:typing-metrics-explained
  - article:what-is-keyboard-layout-optimisation
keywords:
  - how is sfb calculated
  - same finger bigram percentage
  - same finger skipgram definition
  - why do keyboard analyzers give different sfb
  - sfb distance finger speed
pages:
  - lab-compare
  - lab
  - ergopti-benchmarks
history:
  - path: packages/analysis/analyzer/docs/layout-analysis.md
    text: 'Same-finger bigram: two consecutive keys on one finger'
sources:
  - title: Layout analysis engine (Model, Metrics, Ways of typing)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Scores of the other layout analysers
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/analyser-scores.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Default weights of the global layout score
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/score_weights.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: genkey documentation (Finger Speed)
    url: https://semilin.github.io/genkey/docs.html
    publisher: semi (genkey)
    accessed: 2026-12-21
  - title: Oxeylyzer README
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-21
  - title: Keyboard Layout Analyzer
    url: https://patorjk.com/keyboard-layout-analyzer/
    publisher: patorjk.com
    accessed: 2026-12-21
  - title: Keyboard Layout Optimizer
    url: https://dariogoetz.github.io/keyboard_layout_optimizer/
    publisher: Dario Götz
    accessed: 2026-12-21
  - title: Cyanophage keyboard layout optimiser
    url: https://cyanophage.github.io/optimiser.html
    publisher: Cyanophage
    accessed: 2026-12-21
  - title: Analyseur (Ergo-L)
    url: https://ergol.org/stats/
    publisher: Ergo-L
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A [same-finger bigram](term:same-finger-bigram) (SFB) is two keys in a row
pressed by the same finger. On QWERTY, typing `ed` uses the left middle finger
twice: once on the top row, once on the home row. The finger must travel
between the two presses, and nothing else can happen in parallel. That is why
almost every [layout analyzer](term:layout-analyser) reports an SFB
percentage.

The idea is simple. The counting is not. This post explains, step by step, how
the analyzer behind [Ergopti Lab](page:lab) counts SFBs and
[same-finger skipgrams](term:same-finger-skipgram), and why another tool can
give a different number for the same layout and the same text.

## Step 1: count the text once, without any layout

The analyzer starts from a [corpus](term:corpus): a book, a set of articles,
or text you paste. It reads that text once and keeps only counts:

- how often each character appears (unigrams);
- how often each pair of neighboring characters appears
  ([bigrams](term:bigram));
- how often each run of three characters appears
  ([trigrams](term:trigram)).

These counts are called [n-grams](term:n-gram). They do not depend on any
layout, so they are cached and reused for every layout you compare. The text
itself is not kept.

A skipgram needs the first and the last character of a three-character
window, with one character between them. Those pairs are simply the two ends
of each trigram, so the analyzer needs no extra table for them.

::demo{name="ngram-counter"}

## Step 2: map the counts onto keys

Whether a pair is an SFB depends on the layout, so classification happens
only when a layout is scored. The analyzer looks up how each character is
typed and builds a stream of key presses.

A character can need more than one press:

- **A [dead key](term:dead-key)** is a real press. To type `ê` with a dead
  key, you press the circumflex key, then `e`. The dead key is a key of the
  stream on its own finger, so it forms pairs with the key before it and the
  key after it. A dead key on the same finger as the previous letter makes an
  SFB, even though the text shows only one character.
- **A [modifier key](term:modifier-key)** such as Shift or
  [AltGr](term:altgr) is held, not tapped in sequence. It counts in finger
  load, distance and the modifier metrics, but not in bigrams or trigrams.
  Holding Shift for a capital letter does not create an SFB on its own.

The key pairs and triples are rebuilt exactly from the character tables: the
pairs inside one character's sequence come from its unigram count, the pair
across two characters from their bigram, and the triples across three
characters from their trigram. A character the layout cannot type at all is
**unsupported**: it drops out of the pairs it would be part of, and the layout
pays a separate penalty for it.

### When a layout offers several ways

Some layouts can type the same character in two ways, for example a letter on
its own key and again behind a dead key. Ergopti's engine types each
occurrence the way that costs least in its context, as a typist would. It
reads that context from the trigram the character sits in. This choice can
lower a layout's SFB count compared with always using one fixed way. The
repository's design notes show this for Ergo-L, whose SFB share falls when its
second ways are allowed.

## Step 3: decide what counts as an SFB

With the key stream ready, the rules are short:

- **SFB**: two consecutive presses by one finger on two _different_ keys.
- **[Same-key repeat](term:same-key-repeat)**: the same key twice (`ll` in
  "hello"). It is reported on its own and is not an SFB.
- **SFS** (same-finger skipgram): the first and third key of a trigram on one
  finger, again on different keys. In "the" on QWERTY, nothing is shared, but
  in "dec" the `d` and the `c` both fall on the left middle finger, with `e`
  between them on the same finger too, so that triple holds two SFBs and an
  SFS.

Each share is a percentage of the key bigrams or trigrams **without the
space**. Thumbs have one exception: two different keys of the same thumb in a
row, such as a letter on a thumb key followed by the space on that thumb, are
a thumb SFB and are counted.

::demo{name="sfb-highlighter"}

### SFBs are graded by rows

A finger that moves from the home row to the top row works less than one that
jumps from the bottom row to the top row. Ergopti's score grades each SFB by
the rows its finger crosses: same row, one row, or two rows and more. The
two-row SFB costs more. The grades are settings, described in
[How Ergopti scores a layout](post:how-ergopti-scores-a-layout).

## Step 4: add how far the finger travels

A plain percentage treats every SFB alike. But a short index move is not as
bad as a long pinky stretch. So the engine adds a second metric,
[same-finger travel](term:same-finger-travel) (`sfb_distance`):

1. For each SFB, take the distance between the centers of the two keys, in
   millimeters (one key width is 19.05 mm).
2. Multiply it by the finger's factor: pinky {{data:analysis.model.same_finger_factor.pinky}},
   ring {{data:analysis.model.same_finger_factor.ring}}, middle
   {{data:analysis.model.same_finger_factor.middle}} and index
   {{data:analysis.model.same_finger_factor.index}}.
3. Weigh it by how often that pair occurs, and express the sum per 100 key
   bigrams.
4. Add the same sum over the skipgrams, per 100 key trigrams, at a share of
   {{data:analysis.model.sfs_distance_share}}.

The finger factors come from the Cyanophage optimizer. The idea of mixing
SFBs, skipgrams and distance comes from genkey's "finger speed", Oxeylyzer's
distance-weighted same-finger penalty, and the Keyboard Layout Optimizer's
"finger repeats". In the global score, `sfb` weighs
{{data:analysis.weights.sfb}} points per percentage point and `sfb_distance`
{{data:analysis.weights.sfb_distance}} per millimeter. The maintainer chose
them so that about half of the cost of a one-key index SFB is flat and half
follows its travel.

## How other analyzers count {#how-other-analysers-count}

Ergopti Lab also shows each layout's score as other public analyzers compute
it, on the same cached tables. Each one is reimplemented from its published
source, documentation or results, and the repository records how close each
reproduction is. Their choices differ in ways that matter for SFB:

- **Keyboard Layout Analyzer (KLA)** by patorjk simulates typing: fingers
  return home before each character, and each press is compared with the one
  before. Its "same finger" share is one part of a score out of 100.
- **genkey** by semi measures **finger speed**: the distance between two keys
  of one finger divided by the gap between them, with each finger's
  dexterity. It counts skipgrams with gaps of 1 to 9 characters, each weighted
  less as the gap grows. It keeps only lower-case letters and a few
  punctuation marks, and reads the base layer only.
- **Oxeylyzer** counts SFBs and skipgrams with gaps of 1 to 3, each weighted
  less, multiplied by distance and divided by a finger weight. It reads a
  letter block and treats capitals through a Shift token.
- **Keyboard Layout Optimizer** by Dario Götz sums twelve weighted metrics,
  among them "finger repeats". It treats held modifiers as presses of their
  own.
- **cmini**, the AKL community bot, reports SFB over every bigram, inside
  words only, with case folded, base-layer characters only.
- **The Cyanophage optimizer** adds extra weight to pinky and ring SFBs, and
  counts only the part of each metric above a floor.
- **The Ergo-L analyzer** (also in Kalamine) follows dead keys and chains of
  dead keys with its own preference rule. It reports SFU (same finger, other
  key) and SKU (same key) separately. It gives statistics, not a single score,
  and judges a layout by its worst criterion.

Each of these is a reasonable design. They answer slightly different
questions.

## Why the numbers differ between tools

If two tools give different SFB values for the same layout, it is usually not
a bug. Look at these causes first:

1. **The corpus.** A French novel, English Wikipedia and Python code give very
   different pairs. Even two French texts differ.
2. **The character filter.** Some tools drop capitals, digits, accents or
   punctuation before counting. Fewer pairs means a different denominator.
3. **Spaces and line breaks.** Most tools, Ergopti's included, leave the space
   out of SFB. Some cut n-grams at every space or line end.
4. **Dead keys and AltGr.** Most analyzers see one key per character and drop
   a character behind a dead key, or count it as unknown. Ergopti's engine and
   Ergo-L's follow the dead key and count its press.
5. **Fingering and geometry.** Which finger presses each key differs: the
   number row, the angle mod, which thumb presses the space. A row-staggered
   board and an [ortholinear keyboard](term:ortholinear-keyboard) give
   different distances.
6. **Skipgram gap.** Ergopti counts a gap of one character only, so its key
   stream stays exact. genkey goes up to nine, Oxeylyzer up to three.
7. **Choice of ways.** Typing each character the cheapest way in context, as
   Ergopti does, can give a lower SFB than a fixed way.

## Reproduce it in Ergopti Lab

You can check every step yourself in
[Compare layouts in Ergopti Lab](page:lab-compare):

1. Choose the corpus, or paste your own text.
2. Choose the keyboard (ISO, ANSI, ortholinear, a split board) and, if you
   want, your own finger model.
3. Pick the layouts. The SFB, SFS and same-finger travel appear with the other
   metrics.
4. Open "Other analyzers" to see each tool's official score next to its score
   under your own fingering.
5. Use "Trace" to type a short text and see which pairs are penalized, key by
   key.
6. Copy the link: it keeps the corpus, layouts and settings, so someone else
   sees the same numbers.

::demo{name="layout-compare"}

For a measured example, on the French Wikipedia sample Ergopti's SFB is
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}} and AZERTY's
{{data:analysis.azerty.sfb.fr_wikipedia_1m}}; on the English sample, Ergopti's
is {{data:analysis.ergopti.sfb.en_wikipedia_1m}} and QWERTY's
{{data:analysis.qwerty.sfb.en_wikipedia_1m}}. These values come from the
analyzer, not from this page. They will change with the corpus and the layout
version, which is exactly the point of the steps above.

## What to keep in mind

- An SFB is two _different_ keys on one finger in a row; a repeat of the same
  key is counted apart.
- Ergopti counts the text once, then maps the counts onto each layout's keys.
- Dead keys are presses and can create SFBs; held modifiers are not part of
  the pairs.
- Same-finger travel adds distance and finger strength to the plain
  percentage.
- Different tools filter, finger and count differently. Compare numbers only
  from the same tool, corpus and keyboard.
- For a broader view of these metrics, read
  [Typing metrics explained](article:typing-metrics-explained).

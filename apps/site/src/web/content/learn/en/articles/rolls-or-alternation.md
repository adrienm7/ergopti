---
type: article
slug: rolls-or-alternation
locale: en
title: 'Rolls or alternation? What the measurements say'
summary: Dvorak's layout was built around switching hands on nearly every letter. Later designers, from Lillian Malt in 1977 to today's roll-first layouts, argued that some same-hand runs are just as fast. The few timing studies we have are small and mixed. This article walks through them.
description: Dvorak's hand alternation against Malt's and Dickens's timing data and modern roll-first layouts, with what the evidence can and cannot show.
category: metrics
related_terms:
  - alternation
  - roll
  - inward-roll
  - outward-roll
  - redirect
  - same-hand-run
related:
  - article:reproducing-lillian-malts-1977-tables
  - article:redirects-and-bad-redirects-sturdy
  - article:dvorak-claims-and-the-fable-of-the-keys
  - article:how-ergopti-scores-a-layout
  - article:typing-metrics-explained
keywords:
  - rolls vs alternation keyboard layout
  - hand alternation dvorak
  - inward rolls faster typing
  - is hand alternation faster
  - keyboard roll definition
pages:
  - ergopti
  - lab-compare
  - lab
sources:
  - title: 'Science: Digraphic Typewriter'
    url: https://time.com/archive/6752998/science-digraphic-typewriter/
    publisher: TIME, 10 July 1933
    accessed: 2026-12-22
  - title: Dvorak keyboard layout (secondary)
    url: https://en.wikipedia.org/wiki/Dvorak_keyboard_layout
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:3 (Tables 1 to 3)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_003.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:4 (Table 4)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_004.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:6 (requirements)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: 'Typing Data: Preliminary Analysis'
    url: https://mathematicalmulticore.wordpress.com/2011/11/27/typing-data-preliminary-analysis/
    publisher: Michael Dickens (Mathematical Multicore)
    accessed: 2026-12-22
  - title: 'New Keyboard Layout Project: Have We Been Mistaken All Along?'
    url: https://mathematicalmulticore.wordpress.com/2010/06/24/new-keyboard-layout-project-have-we-been-mistaken-all-along/
    publisher: Michael Dickens (Mathematical Multicore)
    accessed: 2026-12-22
  - title: Typing optimiser costs (values.c)
    url: https://raw.githubusercontent.com/michaeldickens/Typing/master/values.c
    publisher: Michael Dickens
    accessed: 2026-12-22
  - title: A different philosophy in designing keyboard layouts
    url: https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/
    publisher: OJ Bucao (Workman)
    accessed: 2026-12-22
  - title: Colemak FAQ
    url: https://colemak.com/FAQ
    publisher: Colemak
    accessed: 2026-12-22
  - title: Keyboard layouts doc, 3rd edition (chapter 8, trigram stats)
    url: https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
    publisher: AKL community
    accessed: 2026-12-22
  - title: Glossaire (SHB, SHU)
    url: https://ergol.org/ressources/glossaire/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Oxeylyzer README (Inrolls and Outrolls)
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-22
  - title: Informations sur la disposition Ergopti
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

Should your two hands take turns, or should one hand type a few letters in a
quick ripple? [Alternation](term:alternation) and [rolls](term:roll) are the
two big schools of layout design. Dvorak bet on alternation in the 1930s.
Lillian Malt, Michael Dickens and today's roll-first designers bet on rolls.
Few people have measured the question, and their data is small. Here is what
each side claimed, and what the numbers actually show.

## Why did Dvorak make the hands take turns? {#dvorak-let-the-hands-take-turns}

August Dvorak and William Dealey designed their layout for typewriters. TIME's
1933 report says it aimed "to make both hands do equal amounts of work". It also
quotes Dvorak's claim that "no word or syllable" can be written by the right
hand alone. Wikipedia, a secondary source, sums up the method: vowels on the
left home row, common consonants on the right, so that almost every syllable
needs both hands.

The logic was sound for the machine. While one hand strikes, the other gets
ready. The Ergo-L glossary still describes Dvorak's preference for alternation
as tied to the constraints of mechanical typewriters.

## What did Malt find about same-hand runs? {#malt-some-same-hand-runs-are-fast-too}

In 1977 Lillian Malt timed experienced typists keying short sequences for ten
seconds and counted keystrokes per second (kps). Malt calls same-hand
neighbors "lateral" keying and alternating hands "contra-lateral". These are
the paper's own numbers.

Two-finger pairs (Tables 1 and 2, the electric-keyboard rows):

- lateral pairs varied a lot, from 11.00 kps for `jk` down to 6.34 for `as`;
- contra-lateral pairs stayed close, between 10.32 and 10.74.

So the best same-hand pair (`jk`, index and middle) matched alternation, and
the worst ones (involving the pinky and ring finger) fell far behind. Malt
blamed unequal finger lengths and awkward stretches, not weakness alone.

Four-finger runs (Table 4, two operators, each on a mechanical and an
electric machine):

| Sequence (QWERTY home row)        | Op. 1 mech. | Op. 1 elec. | Op. 2 mech. | Op. 2 elec. |
| --------------------------------- | ----------- | ----------- | ----------- | ----------- |
| Inward lateral `asdf;lkj`         | 5.4         | 6.6         | 6.0         | 11.4        |
| Inward contra-lateral `a;sldkfj`  | 5.5         | 6.4         | 7.0         | 7.6         |
| Outward lateral `fdsajkl;`        | 5.0         | 5.1         | 5.6         | 10.6        |
| Outward contra-lateral `fjdksla;` | 4.8         | 4.4         | 7.7         | 7.7         |

The paper says "these lateral sequences are all keyed faster than the
contra-laterals". The table is more mixed than that: on the mechanical
machine, operator 2 keyed the alternating runs faster. What does stand out is
operator 2 on the electric keyboard, with inward runs far ahead. Two people,
a few seconds each: a hint, not proof.

From this Malt drew a balanced rule: allow "lateral as well as contra-lateral
keying", but avoid long runs on one hand. The Maltron layout aims for a mix,
not for Dvorak's maximum alternation. More on Malt's paper is in
[Reproducing Lillian Malt's 1977 tables](article:reproducing-lillian-malts-1977-tables).

## What did Dickens measure on one typist? {#dickens-timing-one-typist}

Michael Dickens, who signs as MTGAP, logged their own typing with the
Amphetype program, on QWERTY and on their own layout. In a 2011 post they grouped
three-key sequences by shape. On the MTGAP 2.0 layout, the average speeds were:

| Trigram shape                       | Average speed |
| ----------------------------------- | ------------- |
| two keys on one hand, then a switch | 118 wpm       |
| full alternation                    | 107 wpm       |
| all three on one hand               | 104 wpm       |
| contains an inward roll             | 121 wpm       |
| contains an outward roll            | 110 wpm       |

Dickens was careful: "It would be premature to draw conclusions from these
data." It is one typist. Common trigrams are also typed faster just because
they are common, which Dickens measured too.

Still, the pattern pointed somewhere. The optimizer's cost table rewards an
inward roll (−40) and slightly penalizes an outward one (+5). In 2010 Dickens
had already asked whether designers were "mistaken all along" to put finger
travel first. The generator had just traded distance for inward rolls and very
low same-finger use.

## Why do later layouts put rolls first? {#the-modern-view-rolls-first-with-limits}

Later designers mostly sided with rolls. OJ Bucao, who made Workman in 2010,
wrote: "I preferred a high SHU (low alternation) over a low SHU (high
alternation)". SHU is same-hand use. He added that high alternation suits
mechanical typewriters more than modern keyboards. Colemak's FAQ says Dvorak
gets its higher alternation "in the expense of" more same-finger use, an
unbalanced load and fewer "handroll combos".

Oxeylyzer and the Keyboard Layouts Doc count a roll as Dickens's fastest
shape: two keys on one hand next to a switch. The Keyboard Layouts
Doc describes the trade-off plainly. Less alternation brings more rolls, but
also more [redirects](term:redirect); more alternation brings fewer of both.
Most layouts keep all vowels on one hand, which keeps a "healthy amount" of
alternation. The Sturdy example in
[Redirects and bad redirects](article:redirects-and-bad-redirects-sturdy)
shows what happens when a generator pushes rolls hard.

## How does Ergopti get rolls without losing alternation? {#ergopti-rolls-without-losing-alternation}

Ergopti takes a middle road, in its author's words. The layout's site says it
was "designed from the start to maximize rolls, but without sacrificing hand
alternation" (our translation). Its vowels sit on the left, like bépo and
Optimot, so it keeps their level of alternation. Its right-hand home row,
`S N T R`, was chosen so that `NT`, the most frequent French consonant pair,
and `NTR` are typed as rolls. The site also admits a trade: `W` sits on the
left index, which breaks strict alternation but gives English rolls such as
`WO` and `OW`.

Here is how our engine sees a few layouts. These are our numbers, on one
corpus each, so compare rows, not tools.

| Our engine                 | Inward rolls                                      | Outward rolls                                      | Alternation                                           |
| -------------------------- | ------------------------------------------------- | -------------------------------------------------- | ----------------------------------------------------- |
| Dvorak, English Wikipedia  | {{data:analysis.dvorak.roll_in.en_wikipedia_1m}}  | {{data:analysis.dvorak.roll_out.en_wikipedia_1m}}  | {{data:analysis.dvorak.alternation.en_wikipedia_1m}}  |
| Colemak, English Wikipedia | {{data:analysis.colemak.roll_in.en_wikipedia_1m}} | {{data:analysis.colemak.roll_out.en_wikipedia_1m}} | {{data:analysis.colemak.alternation.en_wikipedia_1m}} |
| Ergopti, English Wikipedia | {{data:analysis.ergopti.roll_in.en_wikipedia_1m}} | {{data:analysis.ergopti.roll_out.en_wikipedia_1m}} | {{data:analysis.ergopti.alternation.en_wikipedia_1m}} |
| Bépo, French Wikipedia     | {{data:analysis.bepo.roll_in.fr_wikipedia_1m}}    | {{data:analysis.bepo.roll_out.fr_wikipedia_1m}}    | {{data:analysis.bepo.alternation.fr_wikipedia_1m}}    |
| Ergopti, French Wikipedia  | {{data:analysis.ergopti.roll_in.fr_wikipedia_1m}} | {{data:analysis.ergopti.roll_out.fr_wikipedia_1m}} | {{data:analysis.ergopti.alternation.fr_wikipedia_1m}} |

Note one difference in counting. Our rolls are two-key pairs on one hand,
while alternation is a three-key pattern. Oxeylyzer and the AKL doc count rolls on
three keys. The numbers in the table cannot be set against an AKL roll figure.

::demo{name="roll-visualiser"}

## So which is faster?

Honestly, nobody knows for sure. The evidence is:

- Malt: two operators and ten seconds per run, with mixed results;
- Dickens: one typist, on their own layouts;
- everything else: designers' experience and analyzer scores, which reward
  whatever their authors already believed.

What the data does suggest is narrower. Pairs on the strong fingers (index and
middle) can be as fast as alternation, while pairs on the pinky and ring finger
tend to be slow. Inward runs feel better to many people than outward ones. A
layout that gets rolls on the strong fingers and alternation elsewhere follows
all of that. Your own comfort may differ, so try the patterns before you trust
anyone's weights, ours included. If you have symptoms of pain while typing,
speak to a health professional; no layout choice replaces that.

## What is worth keeping in mind? {#what-to-keep-in-mind}

- Dvorak designed for alternation on typewriters; Malt, Dickens, Workman and
  the AKL moved toward rolls.
- Malt's 1977 timings show strong-finger same-hand pairs as fast as
  alternation, and weak-finger pairs much slower.
- Dickens found "two on one hand, then switch" and inward rolls fastest in their
  own typing, and warned against firm conclusions.
- More rolls tend to bring more redirects.
- Ergopti aims for rolls while keeping bépo-like alternation, and says where it
  gives some up.

---
type: post
slug: reproducing-lillian-malts-1977-tables
locale: en
title: "Lillian Malt's 1977 tables: reproducing an old benchmark"
summary: In 1977 Lillian Malt published tables comparing QWERTY, Dvorak and the Maltron layout on a large, named English corpus. That makes them a rare outside check for a layout analyser. This post reads the tables, explains what they count, and shows where our own numbers can and cannot match them.
description: Lillian Malt's 1977 home-row and same-finger tables for QWERTY, Dvorak and Maltron, and what it takes to reproduce them with a modern analyser.
related_terms:
  - home-row-usage
  - same-finger-bigram
  - corpus
  - hand-balance
  - thumb-cluster
  - layout-analyser
related:
  - post:how-we-measure-sfb
  - post:rolls-or-alternation
  - post:testing-a-layout-analyser
  - post:corpora-decide-layouts
  - article:typing-metrics-explained
keywords:
  - lillian malt maltron layout
  - maltron keyboard home row percentage
  - maltron e on thumb
  - dvorak home row percentage brown corpus
  - keyboard layout analyser validation
pages:
  - lab-compare
  - lab
  - ergopti-benchmarks
history:
  - path: docs/research/layouts/blog-ideas.md
    text: "Lillian Malt's 1977 tables: reproducing a forgotten benchmark"
  - path: docs/research/layouts/maltron.md
    text: "Malt's Brown-corpus tables could serve as"
sources:
  - title: Keyboard design in the electronic era, p. 6:1
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_001.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:4
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_004.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:6 (requirements and corpus)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:7 (Tables 6 to 10)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Keyboard design in the electronic era, p. 6:8 (conclusion and references)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_008.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-22
  - title: Maltron History
    url: https://www.maltron.com/maltron-history.html
    publisher: PCD Maltron
    accessed: 2026-12-22
  - title: Maltron keyboard (secondary)
    url: https://en.wikipedia.org/wiki/Maltron_keyboard
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Pressing E with the thumb
    url: https://precondition.github.io/pressing-e-with-the-thumb
    publisher: Precondition
    accessed: 2026-12-22
  - title: Layout analysis engine (Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

Most layout statistics you find online come from a tool, a text and a setting
that nobody wrote down. Lillian Malt's 1977 paper is different. It names its
corpus, gives its counts, and compares three layouts side by side. Almost
fifty years later, those tables are still one of the few outside benchmarks a
[layout analyser](term:layout-analyser) can try to match. Here is what they
say, and what it takes to reproduce them.

## The paper and its corpus

Lillian G. Malt presented "Keyboard design in the electronic era" as paper
No. 6 at the PIRA Eurotype Forum in London, on 14–15 September 1977. Malt
worked with Stephen Hobday of PCD, who built the contoured, split
PCD-Maltron keyboard. The paper describes both that keyboard and its letter
layout, then called Maltron Mark II.

The method section is short but precise. Every figure is "based on letter
frequencies in 1013232 words", a total of 5,930,220 keystrokes "including
spaces and most used punctuation". The source is Kucera and Francis,
_Computational analysis of present-day American English_ (1967), the word
counts known as the Brown corpus. A second set of figures covers only the 100
commonest words, which occur 481,200 times in that corpus.

That is rare. Many layout READMEs today give a percentage with no corpus at
all. Malt tells you which text, how big, and what was counted.

## The thumb E

The Maltron layout puts `E`, the most frequent English letter, on a left
thumb key, with Space on the right thumb. Malt argues that the thumbs are the
strongest and most flexible digits. The paper credits the left thumb with
reducing the load on the other fingers, and says it is "chiefly responsible"
for the drop in same-finger keying and hurdles.

This choice matters for reproduction. A standard keyboard has no free thumb
key for a letter, so most analysers cannot even place Maltron's `E`. Our
library holds a Maltron entry with `E` on a thumb key next to the space, so
the engine can type it. Precondition's essay on thumb `E` shows what the
choice costs on today's boards: long space bars have to go and, as a reader
quoted there notes, that thumb key is no longer free for a modifier or a layer
shift.

## The tables

Pages 6:6 and 6:7 hold the results. The values below are copied as printed,
all from Malt's paper and the Brown corpus.

| Table | What it counts                                  | QWERTY        | Dvorak        | Maltron Mark II |
| ----- | ----------------------------------------------- | ------------- | ------------- | --------------- |
| 6     | Letters keyed on the home row, all language     | 43.62%        | 73.31%        | 77.89%          |
| 6     | Same, 100 commonest words                       | 51.88%        | 86.25%        | 90.52%          |
| 7     | One finger keying twice in succession (count)   | 273,450       | 83,700        | 24,826          |
| 7     | Single-finger hurdles (count)                   | 82,200        | 3,474         | 321             |
| 8     | Left / right index stretches to the centre keys | 12.27 / 13.73 | 9.33 / 7.52   | 4.90 / 5.50     |
| 9     | Left / right hand, eight fingers only           | 57.03 / 42.97 | 44.51 / 55.49 | 48.76 / 51.23   |

Table 10 also gives every digit's share of keystrokes, thumbs included. There,
the Maltron left thumb takes 10.9%.

A **hurdle**, in Malt's words, is when a finger "is required to key across
the home row, from top to bottom alpha character row or from bottom to top
row". Today we would call it a two-row [same-finger bigram](term:same-finger-bigram).
Malt calls these "the slowest movements because of the distance between the
keys".

## Can our analyser reproduce them?

The engine behind [Ergopti Lab](page:lab) measures
[home-row usage](term:home-row-usage), same-finger bigrams and same-key
repeats on any layout it can load. So the question is simple to ask. The
answer has a few honest gaps.

### Gap 1: we do not have the Brown corpus

Malt's tables come from Kucera and Francis's counts of American English texts. Our
repository ships only texts whose licence it has checked, and the Brown
corpus is not among them. So we measure on the closest corpora we do ship:
an English news sample and an English Wikipedia sample. They are modern, and
they are not the same mix of genres.

| Home-row usage (our engine) | English news                                  | English Wikipedia                                  |
| --------------------------- | --------------------------------------------- | -------------------------------------------------- |
| QWERTY                      | {{data:analysis.qwerty.home_row.en_news_1m}}  | {{data:analysis.qwerty.home_row.en_wikipedia_1m}}  |
| Dvorak                      | {{data:analysis.dvorak.home_row.en_news_1m}}  | {{data:analysis.dvorak.home_row.en_wikipedia_1m}}  |
| Maltron                     | {{data:analysis.maltron.home_row.en_news_1m}} | {{data:analysis.maltron.home_row.en_wikipedia_1m}} |

### Gap 2: what is a "home row" when a letter sits on the thumb?

Malt's Table 6 counts "letters keyed on the home row". The paper does not say
whether the thumb `E` counts as a home-row letter. Our `home_row` metric
counts presses on the home row of the board, and a thumb key is not on it. If
Malt counted the thumb as home, our Maltron figure will read lower for that
reason alone, while QWERTY and Dvorak, which have no thumb letter, are not
affected. This is the first thing to check when the numbers disagree.

### Gap 3: what was counted, and over what?

Malt's Table 6 is a share of _letters_. Our home-row metric is a share of
_presses_, and our engine also presses Shift for capitals. Malt's Table 7
gives raw counts, not percentages, and does not say whether a doubled letter
(`ll`) counts as "keying twice in succession". Our engine keeps the two
apart:

| Our engine, English news | Same-finger bigram                       | Same-key repeat                             |
| ------------------------ | ---------------------------------------- | ------------------------------------------- |
| QWERTY                   | {{data:analysis.qwerty.sfb.en_news_1m}}  | {{data:analysis.qwerty.repeat.en_news_1m}}  |
| Dvorak                   | {{data:analysis.dvorak.sfb.en_news_1m}}  | {{data:analysis.dvorak.repeat.en_news_1m}}  |
| Maltron                  | {{data:analysis.maltron.sfb.en_news_1m}} | {{data:analysis.maltron.repeat.en_news_1m}} |

Dividing Malt's counts by the 5,930,220 keystrokes gives rough rates (our
arithmetic on Malt's printed numbers): about 4.6 per 100 keystrokes for
QWERTY, 1.4 for Dvorak and 0.4 for Maltron. Compare the _order_ and the
_ratios_ first, not the exact values.

### Gap 4: the keyboard itself

Malt's full-hand figures use all ten digits for the PCD-Maltron keyboard and
nine for QWERTY and Dvorak, which leave the left thumb idle. The pages we read
do not list the punctuation behind "most used punctuation". These details
change shares at the edges, which is why a reproduction test needs a
tolerance, not an exact match.

## What a match would prove, and what it would not

If our QWERTY and Dvorak home-row shares land close to Malt's on a similar
English text, that is good evidence that the engine assigns keys to rows and
fingers correctly. Those two layouts have no thumb letter, so Gap 2 does not
apply to them. That makes them the cleanest check.

A match would _not_ prove that Maltron is a better layout, or that home-row
share is the right goal. It would only show that two counts, made fifty years
apart, agree on the same question. Wikipedia also notes that the Maltron
article relies on sources close to the subject. The tables are the
designer's own, made to support a design. We found no independent study that
repeated them.

That is why the repository plans this check as a maintainer test rather than
a claim on a product page: it downloads or reads the outside input at run
time, and it pins each value with the rounding its source printed. You can
already run the comparison yourself in
[Compare layouts](page:lab-compare): choose QWERTY, Dvorak and Maltron, pick an
English corpus, and read the home-row and same-finger rows.

::demo{name="row-usage-chart"}

## Malt's other lesson

The paper also lists six requirements for fast keying: balance the hands and
fingers, keep common letters under the digits, avoid hurdles and the same
finger twice, and mix "lateral" (same-hand) with "contra-lateral"
(alternating) keying. Malt timed typists and found that some same-hand
sequences were as fast as alternation. That finding, and how it fits with
Dvorak's view, is the subject of
[Rolls or alternation?](post:rolls-or-alternation).

## What to keep in mind

- Malt's 1977 tables are rare because they name their corpus: the Brown
  corpus, 5,930,220 keystrokes with spaces and common punctuation.
- Maltron puts `E` on a thumb. Whether that counts as "home row" changes the
  comparison.
- We do not ship the Brown corpus, so our numbers come from modern English
  samples and will not match exactly.
- QWERTY and Dvorak are the cleanest check of an analyser against Malt.
- A reproduced number checks the analyser, not the layout. For more on
  checking tools, read [Testing a layout analyser](post:testing-a-layout-analyser).

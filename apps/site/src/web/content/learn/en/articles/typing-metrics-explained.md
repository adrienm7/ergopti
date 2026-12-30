---
type: article
slug: typing-metrics-explained
locale: en
title: What do typing metrics like SFB and rolls mean?
summary: Layout analyzers count how your fingers move over a text. Same-finger bigrams (SFB) are two keys in a row on one finger; rolls are smooth same-hand movements. Scissors and stretches pull fingers apart; finger load shows who does the work. Most are percentages, and their weight in a score is a judgment call.
description: Plain definitions of every keyboard layout metric (SFB, SFS, rolls, redirects, scissors, LSB, finger load, distance, WPM) with QWERTY examples.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson, Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/
    publisher: Aalto University
    accessed: 2026-12-22
  - title: Observations on Typing from 136 Million Keystrokes, full paper (PDF)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Aalto University
    accessed: 2026-12-22
  - title: Ergo-L analyzer
    url: https://ergol.org/stats/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Colemak Mod-DH
    url: https://colemakmods.github.io/mod-dh/
    publisher: Colemak Mods
    accessed: 2026-12-22
  - title: The Workman Keyboard Layout Philosophy
    url: https://workmanlayout.org/
    publisher: OJ Bucao
    accessed: 2026-12-22
  - title: Oxeylyzer
    url: https://github.com/O-X-E-Y/oxeylyzer
    publisher: GitHub
    accessed: 2026-12-22
  - title: genkey
    url: https://github.com/semilin/genkey
    publisher: GitHub
    accessed: 2026-12-22
  - title: keycraft
    url: https://github.com/rbscholtus/keycraft
    publisher: GitHub
    accessed: 2026-12-22
  - title: Keyboard Layout Analyzer
    url: https://patorjk.com/keyboard-layout-analyzer/
    publisher: patorjk.com
    accessed: 2026-12-22
  - title: Typewriter keyboard, US patent 2,040,248 (August Dvorak and William L. Dealey)
    url: https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/2040248
    publisher: United States Patent and Trademark Office
    accessed: 2026-12-22
  - title: Monkeytype About page source
    url: https://raw.githubusercontent.com/monkeytypegame/monkeytype/master/frontend/src/ts/components/pages/AboutPage.tsx
    publisher: Monkeytype on GitHub
    accessed: 2026-12-22
  - title: Keyboard Layout Analyzer scoring code (analyzer.js)
    url: https://patorjk.com/keyboard-layout-analyzer/js/analyzer.js
    publisher: patorjk.com
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - roll
  - alternation
  - redirect
  - scissor
  - lateral-stretch-bigram
  - finger-load
  - travel-distance
  - words-per-minute
related:
  - article:what-is-keyboard-layout-optimization
  - article:how-to-choose-a-keyboard-layout
  - article:how-we-measure-sfb
  - article:how-ergopti-scores-a-layout
keywords:
  - what is SFB keyboard
  - same finger bigram
  - keyboard layout rolls
  - keyboard scissors
  - keyboard redirects
  - lateral stretch bigram
  - finger effort keyboard
  - keyboard layout statistics
  - how is wpm calculated
pages:
  - lab-compare
  - lab
  - ergopti-benchmarks
---

Typing metrics describe how your fingers move as you type on a given layout. The most
important is the same-finger bigram (SFB): two different keys in a row pressed by one
finger. Others count smooth rolls, awkward redirects, stretches, finger workload and
travel distance. Most are percentages of the text, and how much each one matters is a
choice.

## Where do typing metrics come from?

An analyzer takes a [corpus](term:corpus), a large sample of text, and counts
its [bigrams](term:bigram) (pairs of characters in a row),
[trigrams](term:trigram) (triples) and [skipgrams](term:skipgram) (pairs with
one character between). It places every character on a key and a finger, then
sorts each pair or triple into categories. A metric is usually the share of
all pairs (or triples) that fall into one category.

So a metric always belongs to three things: a layout, a corpus and a keyboard.
QWERTY's SFB rate on English Wikipedia is
{{data:analysis.qwerty.sfb.en_wikipedia_1m}}; on a French text or on code it
would be different. The examples below use standard QWERTY
[touch-typing](term:touch-typing) fingering: the left pinky types Q, A, Z; the
left ring finger W, S, X; the left middle finger E, D, C; the left index R, F,
V, T, G, B; mirrored on the right with Y, H, N, U, J, M on the index.

## What is a same-finger bigram (SFB)?

A [same-finger bigram](term:same-finger-bigram) is two different keys in a row
typed by the same finger. On QWERTY, `ed` is one: the left middle finger
presses E, then moves down a row to press D. Others are `un` and `my` (right
index), `ol` (right ring), and `rt` or `gr` (left index).

**Why it matters.** With two fingers, the second can get ready while the first
is still pressing. With one finger, nothing can overlap: press, move, press. A
study of 136 million keystrokes summarizes older research showing that letter
pairs on the same finger are about 80 ms slower than pairs on different hands.
The site of Ergopti makes the same point in plain words: you cannot type an
SFB "in parallel".

**How to read it.** Lower is better. An SFB can never reach zero, because some
letters, like E, combine with almost every other letter. Pressing the same key
twice (`ll`, `ee`) is a [same-key repeat](term:same-key-repeat), counted apart,
because the finger does not move.

**The judgment call.** Analyzers also differ on whether an SFB that jumps from
the bottom row to the top row should cost more than one between neighboring
keys. Some weigh by distance ([same-finger travel](term:same-finger-travel)).
Ergopti Lab grades SFBs by the rows crossed and adds a distance term. The article
[How we measure SFB](article:how-we-measure-sfb) goes into detail.

::demo{name="sfb-highlighter"}

### What is a same-finger skipgram (SFS)?

A [same-finger skipgram](term:same-finger-skipgram) is the same problem one
letter apart: the first and third keys of a trigram on the same finger, with a
different finger in the middle. On QWERTY, `r_g` in "rage" is one (R and G are
both left index). The finger has a little more time than in an SFB, so most
analyzers weigh it less. QWERTY's SFS on English Wikipedia:
{{data:analysis.qwerty.sfs.en_wikipedia_1m}}.

## What are rolls, alternation and redirects?

These metrics look at the order of hands and fingers.

- **[Alternation](term:alternation)**: the hands take turns. In "the" on
  QWERTY, T is left, H right, E left. While one hand presses, the other gets
  ready. Ergopti's site describes it as "parallelizing" typing across the two
  hands. The same keystroke study found that pairs typed by different hands are
  30 to 60 ms faster than pairs on the same hand, again summarizing earlier
  work.
- **[Roll](term:roll)**: two keys on the same hand, with different fingers,
  often so fast that the second key goes down before the first comes up. An
  [inward roll](term:inward-roll) moves toward the index, like `we` on QWERTY
  (ring finger, then middle); an [outward roll](term:outward-roll) moves toward
  the pinky, like `io` (right middle, then ring). Most people find inward rolls
  smoother. A [three-key roll](term:three-key-roll) keeps one direction over
  three keys.
- **[Redirect](term:redirect)**: three keys on one hand where the direction
  changes in the middle. "sad" on QWERTY goes ring, pinky, middle: out, then
  in. A redirect without the index finger is a
  [bad redirect](term:bad-redirect), often felt as the clumsiest; "sad" is
  one.
- **[Same-hand run](term:same-hand-run)**: a long stretch on one hand. "after"
  and "were" are typed by the left hand alone on QWERTY.

**How to read them.** More alternation and more rolls are usually good; fewer
redirects are better. But rolls and alternation compete: a layout cannot
maximize both. The Ergopti site notes that the best rolls are on two adjacent
fingers and never more than one row apart, because skipping a finger makes the
movement slower and errors more likely.

::demo{name="roll-visualiser"}

## What are scissors and lateral stretches?

Some same-hand pairs force fingers into awkward shapes.

- **[Scissor](term:scissor)**: two adjacent fingers of one hand, where the
  longer finger has to go down while the shorter goes up. On QWERTY, `cr` and
  `ct` (in "across" and "fact") press C with the middle finger on the bottom
  row, then R or T with the index on the top row. A
  [half scissor](term:half-scissor) is the same over one row, like `dr` in
  "drive". Definitions vary: some analyzers count any two-row jump between
  adjacent fingers.
- **[Lateral stretch bigram](term:lateral-stretch-bigram) (LSB)**: two adjacent
  fingers where one reaches sideways, usually the index to the center columns
  (T, G, B, Y, H, N on QWERTY) or the pinky to the outer keys. `be` and `ge`
  on QWERTY stretch the left index sideways next to the middle finger; `hi`
  does the same on the right. Workman and Colemak-DH were both designed partly
  to reduce sideways moves to the center columns.
- **[Pinky–ring bigram](term:pinky-ring-bigram)**: the two weakest neighboring
  fingers working in a row, like `pl` in "apple".
- **[Row jump](term:row-jump)**: two fingers of one hand on different rows.
  Ergopti Lab grades it by how far apart the fingers and rows are.

**How to read them.** Lower is better. The Ergo-L analyzer recommends keeping
scissors and LSBs as low as possible and treats them among its five main
criteria.

## What do finger load and hand balance measure?

- **[Finger load](term:finger-load)**: the share of presses each finger makes.
  Stronger fingers can do more work. Ergopti's site orders them by strength:
  thumb, index, middle, ring, pinky.
- **[Pinky load](term:pinky-load)**: the two pinkies' share. On QWERTY it
  is {{data:analysis.qwerty.pinky_load.en_wikipedia_1m}} on English
  Wikipedia. Shift, Enter and Backspace add more pinky work that a letter-only
  count can miss.
- **[Finger imbalance](term:finger-imbalance)**: how far the loads are from an
  ideal share. Who sets the ideal? The analyzer does; it is another choice.
- **[Hand balance](term:hand-balance)**: left versus right. Dvorak's 1936
  patent already aimed at "more evenly distributed labor for the individual
  fingers and the two hands".
- **[Home row usage](term:home-row-usage)**: the share of presses on the
  [home row](term:home-row), where fingers rest. On QWERTY it is
  {{data:analysis.qwerty.home_row.en_wikipedia_1m}}, partly because rare
  letters such as J and K sit on the home row while every vowel but A is on
  the top row.

::demo{name="finger-load-heatmap"}

## How is travel distance measured?

[Travel distance](term:travel-distance) is how far fingers move from their home
keys to the keys they press. Ergopti Lab measures it in millimeters per typed
character, with one key width as 19.05 mm, and counts modifier keys too.
QWERTY's figure on English Wikipedia is
{{data:analysis.qwerty.distance.en_wikipedia_1m}} mm per character.

Distance is simple to understand but easy to over-trust. Moving the index one
key is cheap; moving the pinky the same distance is not. That is why Ergopti
Lab grades distance by finger, and why many analyzers combine distance with
finger strength in an [effort model](term:effort-model).

## What does it cost to reach accents and symbols?

Letters are not the whole text. Capitals need Shift, many symbols need
[AltGr](term:altgr), and some accents need a [dead key](term:dead-key): on
French AZERTY, `ê` is typed with the circumflex key and then E.

- **Modifier usage**: the share of characters typed with Shift or AltGr held.
- **AltGr usage**: the part that needs AltGr.
- **Dead key usage**: the share typed through a dead key. On French AZERTY and
  French Wikipedia, {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}}.
- **Unsupported characters**: characters the layout cannot type at all. A good
  analyzer shows them, because a skipped character costs nothing and can make a
  layout look better than it is.

These metrics matter most for French and for code, and they explain why an
English-only layout should not be ranked on a French text without checking
what it can type.

## Why is the weight of each metric a judgment call? {#why-is-the-weight-of-each-metric-a-judgement-call}

Every metric above is measured; how much each one counts is chosen. Tools
disagree:

- The [Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)
  combines distance, finger use and same-finger and same-hand counts into one
  score.
- [genkey](https://github.com/semilin/genkey),
  [Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer) and
  [keycraft](https://github.com/rbscholtus/keycraft) let you adjust the weights.
- The [Ergo-L analyzer](https://ergol.org/stats/) gives no global score at all
  and judges a layout by its worst criterion. It quotes Goodhart's law: when a
  metric becomes a target, it stops being a good metric.

Ergopti Lab gives each metric a weight in points per percentage point. In the
default settings, an SFB weighs {{data:analysis.weights.sfb}} points, an SFS
{{data:analysis.weights.sfs}} and an inward roll
{{data:analysis.weights.roll_in}} (as a reward). You can change any of them in
the [Comparer](page:lab-compare) and watch the ranking move. The article
[How Ergopti scores a layout](article:how-ergopti-scores-a-layout) explains the
whole model.

## How are words per minute and accuracy measured?

These measure the typist, not the layout.

- **[Words per minute](term:words-per-minute) (WPM)**: text entry research
  counts a "word" as any five characters. The 136-million-keystroke study
  computes WPM as the transcribed length in words divided by the time from the
  first to the last keypress, in minutes. Its 168,000 volunteers averaged 51.56
  WPM (standard deviation 20.2).
- **[Accuracy](term:typing-accuracy)** and error rate: the same study measures
  the uncorrected error rate as the edit distance between the text shown and
  the text typed, divided by the longer length. Its average was 1.167%.
  Typing tests may count differently: Monkeytype defines accuracy as the
  percentage of correctly pressed keys, so an error you fixed with Backspace
  still counts.

A [typing test](term:typing-test) gives these numbers for one person on one
day. Analyzers estimate effort for any typist. The two answer different
questions.

## What should you remember?

- A metric is a share of letter pairs or triples, for one layout, one corpus
  and one keyboard.
- SFB is the most watched metric: one finger pressing two different keys in a
  row cannot overlap its movements.
- Rolls and alternation describe flow; redirects, scissors and lateral
  stretches describe awkwardness.
- Finger load, pinky load, home row usage and distance describe who works and
  how far.
- Modifiers, dead keys and unsupported characters matter for French and code.
- Weights are opinions. Compare layouts on the same corpus and settings in the
  [Comparer](page:lab-compare), and trust your own hands too.

---
type: article
slug: what-is-keyboard-layout-optimisation
locale: en
title: What is keyboard layout optimization?
summary: Keyboard layout optimization means choosing where each letter goes so that typing your usual text takes less effort. You count the letter pairs and triples of a large text and give each kind of movement a cost. Then you add the costs up and search for the layout with the lowest total.
description: How keyboard layouts are measured and optimized, from QWERTY's history and Dvorak's patent to modern analyzers, metrics and search methods.
sources:
  - title: Typewriter keyboard, US patent 2,040,248 (August Dvorak and William L. Dealey)
    url: https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/2040248
    publisher: United States Patent and Trademark Office
    accessed: 2026-12-21
  - title: On the Prehistory of QWERTY (Koichi Yasuoka and Motoko Yasuoka, ZINBUN no. 42)
    url: https://repository.kulib.kyoto-u.ac.jp/server/api/core/bitstreams/dc434be9-80cd-499b-a984-f9fa35954c3b/content
    publisher: Kyoto University Research Information Repository
    accessed: 2026-12-21
  - title: QWERTY
    url: https://en.wikipedia.org/wiki/QWERTY
    publisher: Wikipedia
    accessed: 2026-12-21
  - title: Colemak
    url: https://colemak.com/
    publisher: colemak.com
    accessed: 2026-12-21
  - title: Windows keyboard layouts
    url: https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: Colemak FAQ
    url: https://colemak.com/FAQ
    publisher: colemak.com
    accessed: 2026-12-21
  - title: The Workman Keyboard Layout Philosophy
    url: https://workmanlayout.org/
    publisher: OJ Bucao
    accessed: 2026-12-21
  - title: Colemak Mod-DH
    url: https://colemakmods.github.io/mod-dh/
    publisher: Colemak Mods
    accessed: 2026-12-21
  - title: Disposition de clavier bépo
    url: https://bepo.fr/wiki/Accueil
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Ergo-L
    url: https://ergol.org/
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Ergo-L analyzer
    url: https://ergol.org/stats/
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Optimot
    url: https://optimot.fr/
    publisher: Patrick Jamet
    accessed: 2026-12-21
  - title: Keyboard Layout Analyzer
    url: https://patorjk.com/keyboard-layout-analyzer/
    publisher: patorjk.com
    accessed: 2026-12-21
  - title: genkey
    url: https://github.com/semilin/genkey
    publisher: GitHub
    accessed: 2026-12-21
  - title: Oxeylyzer
    url: https://github.com/O-X-E-Y/oxeylyzer
    publisher: GitHub
    accessed: 2026-12-21
  - title: cmini
    url: https://github.com/Apsu/cmini
    publisher: GitHub
    accessed: 2026-12-21
  - title: Keyboard layout optimizer (Dario Götz)
    url: https://github.com/dariogoetz/keyboard_layout_optimizer
    publisher: GitHub
    accessed: 2026-12-21
  - title: keycraft
    url: https://github.com/rbscholtus/keycraft
    publisher: GitHub
    accessed: 2026-12-21
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson, Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/
    publisher: Aalto University
    accessed: 2026-12-21
last_reviewed: 2026-12-21
related_terms:
  - keyboard-layout
  - layout-analyser
  - layout-optimiser
  - corpus
  - n-gram
  - same-finger-bigram
  - effort-model
  - weighted-score
  - simulated-annealing
  - qwerty
  - dvorak
  - colemak
related:
  - article:typing-metrics-explained
  - article:how-to-choose-a-keyboard-layout
  - article:how-to-learn-a-new-keyboard-layout
  - article:how-to-make-a-custom-keyboard-layout
  - post:how-ergopti-scores-a-layout
  - post:how-we-measure-sfb
keywords:
  - keyboard layout optimisation
  - keyboard layout optimization
  - how are keyboard layouts designed
  - why is qwerty the way it is
  - was qwerty designed to slow typists down
  - keyboard layout analyzer
  - best keyboard layout metrics
  - layout optimizer simulated annealing
pages:
  - lab
  - lab-compare
  - lab-optimise
  - ergopti
  - ergopti-benchmarks
---

A [keyboard layout](term:keyboard-layout) is the map from each key to the
character it types. The keys of your keyboard do not change; the layout is
only a setting of the computer. So you can move letters around for free, and
the question is where each one should go. Keyboard layout optimization is the
craft of answering that question with numbers rather than habit.

## What is a keyboard layout?

Your keyboard sends a code for each physical key. The operating system turns
that code into a character using the layout. [QWERTY](term:qwerty) is named
after the first six letters of its top row. [AZERTY](term:azerty) is the usual
layout in France and Belgium, and [QWERTZ](term:qwertz) in Germany. Many other
layouts exist, and most systems ship several of them.

A layout has more than one level. The [base layer](term:base-layer) types
lower-case letters. Holding Shift gives a second level, and holding
[AltGr](term:altgr) can give a third and fourth. A [dead key](term:dead-key)
types nothing by itself but changes the next letter, for example a circumflex
followed by `e` gives `ê`. All of this is part of the layout, and all of it can
be measured.

## Why is QWERTY arranged the way it is?

A popular story says QWERTY was designed to slow typists down so that the
type bars of early typewriters would not jam. Historians dispute it. In a
paper titled "On the Prehistory of QWERTY", Koichi and Motoko Yasuoka of
Kyoto University call the "slow down the operator" explanation nonsense. They
show that the early Sholes and Glidden Type-Writer was first sold to
telegraph operators, who had to copy Morse code as fast as it arrived. A
keyboard that slowed them down would have been useless. In their account,
the arrangement changed many times during development and "accidentally
grew into QWERTY among the different requirements".

The Wikipedia article on QWERTY gives a similar summary and notes that the
jam story is popular but possibly incorrect. What everyone agrees on is that
QWERTY was not chosen by measuring how fingers move on a modern computer
keyboard. It was fixed in the 1870s and kept because everybody had learned
it.

## How do you measure a keyboard layout?

You cannot measure a layout without text. An analyzer starts from a
[corpus](term:corpus): a large sample of the text you want to type, such as
novels, news, Wikipedia articles or source code. It then counts
[n-grams](term:n-gram): single characters, [bigrams](term:bigram) (two
characters in a row) and [trigrams](term:trigram) (three in a row). It also
counts [skipgrams](term:skipgram), pairs with one character in between.

With these counts, the analyzer places every character on its key and finger
and asks how the hand moves. Each kind of movement becomes a metric, usually
the percentage of bigrams or trigrams that show it:

- [Same-finger bigrams](term:same-finger-bigram) (SFB): two different keys in
  a row on one finger, such as `ed` on QWERTY, both typed by the left middle
  finger. The finger has to travel before it can press again. A large study of
  168,000 online typists summarizes earlier research showing that pairs on the
  same finger are much slower than pairs on different hands.
- [Same-finger skipgrams](term:same-finger-skipgram) (SFS): the same problem,
  one character apart.
- [Rolls](term:roll): two or three keys on one hand, with different fingers,
  moving in one direction. Many typists find an
  [inward roll](term:inward-roll), toward the index, smooth.
- [Alternation](term:alternation): the hands take turns, left then right then
  left.
- [Redirects](term:redirect): one hand changes direction in the middle of a
  trigram, which many people find awkward.
- [Scissors](term:scissor) and [lateral stretch bigrams](term:lateral-stretch-bigram)
  (LSB): adjacent fingers forced far apart, up and down or sideways.
- [Finger load](term:finger-load): how much work each finger does, with special
  care for the [pinkies](term:pinky-load).
- [Travel distance](term:travel-distance): how far fingers move from the
  [home row](term:home-row).

The article [Typing metrics explained](article:typing-metrics-explained) gives
each metric a plain definition, a QWERTY example and the reason it matters.

::demo{name="layout-compare"}

## How do analyzers turn many metrics into one score? {#how-do-analysers-turn-many-metrics-into-one-score}

A list of twenty percentages does not tell you which layout is better. So most
tools build an [effort model](term:effort-model): each metric gets a weight,
and the [weighted score](term:weighted-score) is the sum of each metric times
its weight. Rewards such as rolls count with the opposite sign to penalties
such as SFBs.

The weights are a judgment, not a law of nature. One tool may say an SFB
costs five times a scissor; another may say three. Each analyzer makes its own
choices, and they disagree:

- The [Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)
  (KLA) by patorjk compares layouts in the browser and gives a single score
  built from distance, finger use and same-finger and same-hand counts.
- [genkey](https://github.com/semilin/genkey) evaluates and generates layouts
  with adjustable weights; its author used it to make the Semimak layout.
- [Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer) analyzes layouts and can
  generate new ones or improve an existing one for a chosen language.
- [cmini](https://github.com/Apsu/cmini) is a layout analyzer in the form of a
  Discord bot. It shows statistics for a layout rather than one total.
- The [Keyboard Layout Optimizer](https://github.com/dariogoetz/keyboard_layout_optimizer)
  by Dario Götz, first built for the German Neo family of layouts, scores
  layouts with many weighted criteria on unigrams, bigrams and trigrams.
- [keycraft](https://github.com/rbscholtus/keycraft) is a command-line tool
  to analyze, rank and optimize layouts with configurable weights.
- The [Ergo-L analyzer](https://ergol.org/stats/) deliberately gives no global
  score. Its authors judge a layout by its worst criterion, and warn, quoting
  Goodhart's law, that a metric turned into a target stops being a good
  metric.

That last warning is worth keeping in mind for every number you see.

### How does Ergopti's own model work?

[Ergopti Lab](page:lab) uses the same idea, and shows each step. Each metric
has a weight in points. A penalty, such as SFBs, counts against the layout; a
reward, such as inward rolls, counts for it. Some weights are graded rather
than flat: an SFB that jumps two rows costs more than one that moves a single
row, and travel by the pinky costs more than the same travel by the index.
A penalty can also have a floor, so that tiny differences between two good
layouts do not decide the ranking.

Because raw points mean little on their own, the Lab also gives each layout a
mark compared with QWERTY on the same corpus and settings. QWERTY always reads
100, and a layout whose total cost is lower than QWERTY's reads more than 100.
The post [How Ergopti scores a layout](post:how-ergopti-scores-a-layout)
explains the details. You can change every weight in the
[Comparer](page:lab-compare) and watch the ranking move, which is a good way
to see how much a "best layout" depends on choices.

## Is there a best keyboard layout?

No single layout wins for everyone. Several trade-offs get in the way:

- **Language.** Letter frequencies differ. A layout tuned for English puts
  rare French letters, accents and [guillemets](term:guillemets) in awkward
  places, and the reverse is true. Bilingual layouts try to balance both,
  which means accepting a little more effort in each language.
- **Corpus.** Code, chat and literature have different n-grams. A layout tuned
  on novels may handle brackets and symbols poorly.
- **Metric weights.** Two honest analyzers with different weights can rank
  the same two layouts in opposite orders.
- **Learning cost.** A layout far from QWERTY or AZERTY takes longer to learn.
  Some designs, like [Colemak](term:colemak), deliberately move few keys.
- **Shortcuts.** Ctrl+Z, X, C and V sit together under the left hand on
  QWERTY. Moving those letters moves the shortcuts too, unless the layout or
  the software keeps them in place.
- **Hardware.** A [row-staggered](term:row-stagger) board, an
  [ortholinear](term:ortholinear-keyboard) one and a
  [columnar-staggered](term:columnar-stagger) one change which movements are
  easy. Mods such as the [angle mod](term:angle-mod) exist because of this.
- **Speed is not proven.** Analyzers measure movement, not words per minute.
  Whether any alternative makes people type much faster than QWERTY has long
  been debated.

The article [How to choose a keyboard layout](article:how-to-choose-a-keyboard-layout)
turns these trade-offs into questions you can answer for yourself.

## How does an optimizer search for a better layout? {#how-does-an-optimiser-search-for-a-better-layout}

There are far too many ways to place thirty letters to try them all. Three
approaches are common.

### Design by hand

A designer starts from principles: frequent letters on the
[home row](term:home-row), vowels on one hand, rare letters on the pinkies.
Then they test and adjust. This is how Dvorak worked, and many modern layouts
still mix hand design with analysis.

### Local search and simulated annealing

A [layout optimizer](term:layout-optimiser) starts from a layout, swaps two
keys, and keeps the swap if the score improves. On its own this gets stuck in
a "local best". [Simulated annealing](term:simulated-annealing) fixes that by
sometimes accepting a worse swap early on, then becoming stricter over time,
like metal cooling slowly. Dario Götz's optimizer uses simulated annealing to
build layouts from scratch.

### Genetic search and other methods

A genetic algorithm keeps a population of layouts, mixes them and keeps the
best children. Dario Götz's optimizer uses one to improve an existing layout
while keeping it close to the original; keycraft uses a method called
Breakout Local Search. Ergopti Lab's [Optimizer](page:lab-optimise) offers
both simulated annealing and a genetic search, and lets you pin keys, keep
the shortcut letters where they are, or limit how many keys may move.

An optimizer is only as good as its score. If the weights are odd, it will
find a layout that is excellent at the wrong thing. Always look at the result
with your own hands, not only at its number.

## How did keyboard layout design develop?

- **1870s: QWERTY.** Shaped by typewriter development and early telegraph
  users, as described above.
- **1936: Dvorak.** August Dvorak and William L. Dealey were granted US patent
  2,040,248 on 12 May 1936 for a "Typewriter keyboard". The patent describes a
  "scientific plan of arranging the keys" to reduce errors and fatigue by
  making frequent letter sequences flow, with work spread more evenly across
  fingers and hands. Windows still lists a "United States-Dvorak" layout
  among its built-in [Dvorak](term:dvorak) options.
- **2006: Colemak.** Shai Coleman released [Colemak](term:colemak) on
  1 January 2006, according to its FAQ. It keeps many QWERTY keys, including
  the Ctrl+Z, X, C and V shortcuts, to make switching easier.
- **2010: Workman.** OJ Bucao published the [Workman](term:workman) layout in
  September 2010, aiming to reduce sideways movement of the index fingers to
  the center columns.
- **Colemak-DH.** The [Colemak-DH](term:colemak-dh) mod moves D and H out of
  the center columns to the bottom row, where the index finger can curl in to
  reach them.
- **BÉPO.** A French layout based on a statistical study of French, with the
  most frequent letters on the home row. [BÉPO](term:bepo) was standardized by
  AFNOR in 2019 as NF Z71-300, an annex of the French keyboard standard.
- **Ergo-L.** [Ergo-L](term:ergo-l) was built by members of the
  QWERTY-Lafayette and BÉPO projects for French, English and code, keeping the
  main shortcuts and direct access to digits.
- **Optimot.** [Optimot](term:optimot), by Patrick Jamet, is optimized for
  French and English and designed for both traditional and ortholinear boards.
- **Today.** Community tools such as genkey, Oxeylyzer, cmini, keycraft and the
  Keyboard Layout Optimizer let anyone measure and generate layouts. Hundreds of
  layouts now exist, and [Ergopti](term:ergopti) is one of them, designed for
  French, English and code. Its measured results are on the
  [benchmarks page](page:ergopti-benchmarks).

## How can you compare layouts yourself?

The fairest comparison uses the same corpus, the same keyboard and the same
weights for every layout. In the [Comparer](page:lab-compare) of Ergopti Lab
you pick a corpus in your language, a keyboard format and a list of layouts,
and see every metric side by side. You can paste your own text, so the
numbers describe what you actually type. The [Optimizer](page:lab-optimise)
then lets you start from any layout and search for a better one under your
own rules. If you want to build one by hand, read
[How to make a custom keyboard layout](article:how-to-make-a-custom-keyboard-layout).

## What should you remember?

- A layout is just a setting; letters can go anywhere.
- QWERTY grew out of 1870s typewriter and telegraph history. The "designed to
  slow typists" story is disputed by historians.
- Analyzers count letter pairs and triples in a corpus and turn movements into
  metrics such as SFB, rolls, redirects and finger load.
- A single score depends on weights that people choose. Different analyzers
  disagree, and some refuse to give one score at all.
- Optimizers search by swapping keys, often with simulated annealing or a
  genetic algorithm, and are only as good as their score.
- There is no best layout for everyone: language, text, shortcuts, hardware and
  learning time all matter.

---
type: post
slug: why-ergopti-puts-e-where-it-is
locale: en
title: Why Ergopti puts E on the middle finger, not the index
summary: E is the most common letter in French and English, yet Ergopti puts it under the left middle finger, not the stronger index. Its author's notes give three reasons, fewer same-finger pairs, better vowel rolls and less load on the index, and say what was traded away. This post sorts what is recorded from what is not.
description: Why the Ergopti layout puts E on the left middle finger and the vowels on the left hand, based on the author's own notes and archived layout files.
related_terms:
  - home-row
  - same-finger-bigram
  - finger-load
  - roll
  - alternation
  - character-frequency
related:
  - post:how-we-measure-sfb
  - post:how-ergopti-scores-a-layout
  - article:how-to-choose-a-keyboard-layout
  - article:what-is-keyboard-layout-optimisation
  - post:how-the-ergopti-layout-was-built
  - post:ergopti-known-compromises-in-key-placement
  - post:how-ergopti-began
  - post:ergopti-remaining-same-finger-bigrams
keywords:
  - ergopti layout design
  - where to put e on a keyboard layout
  - vowels on the left hand keyboard layout
  - why is e not on the index finger
  - ergopti vs bepo
pages:
  - ergopti
  - ergopti-benchmarks
  - lab-compare
history:
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'la mettre ailleurs permet'
  - path: docs/research/layouts/blog-ideas.md
    text: 'Why Ergopti puts E where it is'
sources:
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Distance des doigts aux touches (Ergopti presentation page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/presentation/distance_doigts_touches.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Placement logique des symboles (Ergopti presentation page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/presentation/placement_logique_touches.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Optimisation des roulements (Ergopti presentation page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/presentation/optimisation_roulements.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti layout source (ergopti.toml)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Archived Optim7 layout files (ErgoDox)
    url: https://github.com/adrienm7/ergopti/tree/dev/docs/history/layouts/0_old/ergodox
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Archived Optim7 layout files (ISO)
    url: https://github.com/adrienm7/ergopti/tree/dev/docs/history/layouts/0_old/iso
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Optimot
    url: https://optimot.fr
    publisher: Optimot
    accessed: 2026-12-21
  - title: Disposition de clavier bépo
    url: https://bepo.fr/wiki/Accueil
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Version 1.1 (bépo wiki)
    url: https://bepo.fr/wiki/Version_1.1
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Optimot ISO layout file (KLAnext format)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Changelog (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/changelog.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: xkeyboard-config symbols/fr (variants bepo and bepo_afnor)
    url: https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr
    publisher: freedesktop.org
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

E is by far the most common letter in French and in English. In the French
Wikipedia sample, it is {{data:corpus.fr_wikipedia_1m.char_share.e}} of all
characters; in the English one, {{data:corpus.en_wikipedia_1m.char_share.e}}.
The Ergopti site itself says the index is stronger than the middle finger. So
the obvious move is to put E under the index on the
[home row](term:home-row). [BÉPO](term:bepo), a well-known French layout,
does exactly that.

[Ergopti](page:ergopti) does not. In Ergopti {{data:layout.ergopti.version}},
E sits on the home key of the **left middle finger**, the key where QWERTY has
D. This post explains why, using only what the project has written down. Where
the record is silent, it says so.

## What the layout looks like on the left hand

The layout source in the repository gives the left home row, from pinky to
index, as **A I E U**. O sits above E, on the top row. The right home row,
from index to pinky, is **S N T R**.

The project's own pages describe the split: all vowels are on the left hand,
and the consonants are on the right, except W, B and K. That split matters for
the rest of the story.

::demo{name="finger-load-heatmap"}

## Three home rows side by side

Ergopti did not invent the A I E U order. Here are the home rows of BÉPO 1.1,
of [Optimot](term:optimot), of the first Optim7 snapshot and of Ergopti, read
from each layout's own files. The left side runs from the pinky to the index,
then the inner index key; the right side runs from the inner index key, then
index to pinky. The Optimot file is the
ISO file kept in the Ergopti repository; it states no version number.

| Layout    | Left home row | Right home row | E is under      |
| --------- | ------------- | -------------- | --------------- |
| BÉPO 1.1  | A U I E ,     | C T S R N      | the left index  |
| Optimot   | A I E U ,     | P T S R N      | the left middle |
| Optim7 v1 | A I E U ,     | P S N T R      | the left middle |
| Ergopti   | A I E U .     | V S N T R      | the left middle |

So Optimot had already moved E from BÉPO's index to the middle finger, and
Ergopti kept that order from its very first version. What Ergopti changed
first was the right hand: TSRN became SNTR in Optim7 v1.

## The reasons the author gives

The fullest explanation is on the Ergopti site's "Autocritiques"
(self-criticism) page. The author starts by admitting the choice looks odd:
E shows up in almost every text (except in the novel _La Disparition_, which
manages never to use it). E is so frequent that the site's letter-frequency
keyboard had to use a logarithmic scale, or E would have drowned out every
other key and no colour scale could compare them. Then the page gives three
reasons.

### 1. Fewer same-finger bigrams

The main reason is [same-finger bigrams](term:same-finger-bigram) (SFBs): two
keys in a row pressed by one finger. The index covers two columns, so it
presses six letter keys on the three main rows. The middle finger covers only
one column, three keys.

In the author's words, if E were on the index, all six keys of that finger
could make SFBs with E. And E combines with almost every other letter. So the
index is the worst place for a letter that pairs with everything. U, on the
other hand, combines with few letters, which makes it a much better fit for
the index.

The project does not publish the pairing counts behind this point. A measured
version would be the share of letter pairs that contain E, against the share
that contain U: {{data:corpus.fr_wikipedia_1m.bigram_share_with.e}} against
{{data:corpus.fr_wikipedia_1m.bigram_share_with.u}} on the French sample.
Ergopti's resulting SFB share on that sample is
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}}. To see how those SFBs are
counted, read [How we measure SFB](post:how-we-measure-sfb).

### 2. Better rolls between vowels

The second reason given is that this vowel order "allows very good rolls". A
[roll](term:roll) is two keys of one hand on different fingers, pressed in a
smooth sequence. The site's roll page lists vowel pairs that Ergopti types as
rolls, among them `ai`, `au`, `eu`, `ie`, `oi`, `ou` and `ue`.

You can check a few on the home row. `eu` goes from the middle finger to the
index: an [inward roll](term:inward-roll). `ai` goes from the pinky to the
ring finger, also inward. `ie` goes from the ring finger to the middle finger.
All of these are common in French.

::demo{name="roll-visualiser"}

### 3. Do not overload the index

The third reason is load. The index already handles six keys. Adding the most
frequent letter would risk overloading it. The author writes that it is better
to share the work with the middle finger.

The same page lists "E on the middle finger, not the index" among the layout's
**known flaws** in distance. In theory, it says, the index is stronger and
should be the ideal place for E. But since the index handles six keys, the
author judges that E on the middle finger is "not so bad in practice". The
other placements the page lists as compromises are gathered in
[Ergopti's known compromises in key placement](post:ergopti-known-compromises-in-key-placement).

To see the load on each finger, the analyser reports the left index's share of
presses as {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} and the
left middle finger's as {{data:analysis.ergopti.finger_load_lm.fr_wikipedia_1m}}
on the French sample. See [finger load](term:finger-load) for what these
shares mean.

## Why the vowels are on the left

E's place only makes sense with the vowel split. Ergopti puts all vowels on
the left hand, for [alternation](term:alternation), and the consonants on the
right, where standard keyboards have more keys. The three design steps behind
that split, and its cost for shortcuts such as Ctrl+C, are told in
[How the Ergopti layout was built](post:how-the-ergopti-layout-was-built).

## What the archived layout files show

Ergopti began as **Optim7**, a set of variants of
[Optimot](https://optimot.fr) (see [How Ergopti began](post:how-ergopti-began)).
The repository
keeps many Optim7 layout files in `docs/history/layouts/`. Their names and
contents add a few facts:

- In the archived ISO files, E is on the left middle finger's home key in
  every version but three. In versions 27 to 29, the left home row reads
  U A I E, with E on the index.
- The ErgoDox files carry a short note in their names. Version 27 is named
  "EO sur l'index" (E and O on the index). Version 30 is named "Retour à
  AIEU" (back to AIEU).
- Version 1's name records another early choice: "TSRN en SNTR", the right
  home row taken from BÉPO and Optimot's order to Ergopti's.

So the record shows that E on the index **was tried** and then dropped. Why
the right home row became SNTR is told in
[How Ergopti began](post:how-ergopti-began).

One later step also touched the left hand. The site says the key under the
left index changed several times, from Q to P to W. In the end it became the
special ★ key, and É moved to the left ring finger.

## What each step costs, measured

The author's notes give reasons, not numbers. Our analyser can add numbers
today. The table below measures each layout file on the same French and
English Wikipedia samples. Optim7 v29 is the last snapshot with E on the
index; v30 is the one named "back to AIEU".

| Layout                  | SFB, French                                      | SFB, English                                     | Inward rolls, French                                 | Left index load, French                                     |
| ----------------------- | ------------------------------------------------ | ------------------------------------------------ | ---------------------------------------------------- | ----------------------------------------------------------- |
| BÉPO                    | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}       | {{data:analysis.bepo.sfb.en_wikipedia_1m}}       | {{data:analysis.bepo.roll_in.fr_wikipedia_1m}}       | {{data:analysis.bepo.finger_load_li.fr_wikipedia_1m}}       |
| Optimot                 | {{data:analysis.optimot.sfb.fr_wikipedia_1m}}    | {{data:analysis.optimot.sfb.en_wikipedia_1m}}    | {{data:analysis.optimot.roll_in.fr_wikipedia_1m}}    | {{data:analysis.optimot.finger_load_li.fr_wikipedia_1m}}    |
| Optim7 v29 (E on index) | {{data:analysis.optim7_v29.sfb.fr_wikipedia_1m}} | {{data:analysis.optim7_v29.sfb.en_wikipedia_1m}} | {{data:analysis.optim7_v29.roll_in.fr_wikipedia_1m}} | {{data:analysis.optim7_v29.finger_load_li.fr_wikipedia_1m}} |
| Optim7 v30 (AIEU)       | {{data:analysis.optim7_v30.sfb.fr_wikipedia_1m}} | {{data:analysis.optim7_v30.sfb.en_wikipedia_1m}} | {{data:analysis.optim7_v30.roll_in.fr_wikipedia_1m}} | {{data:analysis.optim7_v30.finger_load_li.fr_wikipedia_1m}} |
| Ergopti                 | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}}    | {{data:analysis.ergopti.sfb.en_wikipedia_1m}}    | {{data:analysis.ergopti.roll_in.fr_wikipedia_1m}}    | {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}}    |

Read it with care. These are our analyser's numbers on our samples; another
tool, or another text, gives other values. And v29 and v30 are whole
snapshots: other keys may differ between them besides the vowels.

## What the analysers miss

Numbers do not settle everything, and the changelog says so openly. Version
2.1 swapped C and G. Every analyser scored it slightly worse: the
[SFB](term:same-finger-bigram) CT, on the ring finger, is more frequent than
the old SC on the index. The author kept the swap anyway. C became easier to
reach, CH became an inward roll, and `cd` lost its SFB. In daily use, the
changelog says, CT turned out less annoying than SC. The other pairs Ergopti
still has are listed in
[Ergopti's remaining same-finger bigrams](post:ergopti-remaining-same-finger-bigrams).

## What the record does not say

Be clear about the limits of the record:

- **No reason is recorded for the return to AIEU after version 29.** The file
  names say what changed, not why. The reasons above come from the site's
  general explanation of the current layout. They may well explain the
  return, but nothing in the repository links them to that specific change.
- **No measured comparison was recorded at the time** of E on the index
  against E on the middle finger. The SFB, roll and load arguments are the
  author's reasoning. The table above is measured today, not the data the
  author used.
- **No design document or decision record** in `docs/` covers the letter
  layout itself. The engineering notes cover the analyser, the drivers and
  the app.
- **No typing study** shows that E on the middle finger is faster or more
  comfortable for people. As with most layout design, the evidence is analyser
  numbers and the author's own experience.

## How to judge it yourself

You do not have to take the author's word for it. In
[Compare layouts in Ergopti Lab](page:lab-compare), you can load Ergopti next
to BÉPO, Optimot and other layouts on the same corpus. Look at SFB,
[home-row usage](term:home-row-usage), rolls and finger load side by side.
Ergopti's home-row share on the French sample is
{{data:analysis.ergopti.home_row.fr_wikipedia_1m}}. You can also edit a copy
of Ergopti in the Lab's editor, swap E and U, and see what moves. How the global score weighs
those changes is in
[How Ergopti scores a layout](post:how-ergopti-scores-a-layout).

Keep in mind that a different choice is not a mistake. BÉPO's designers put E
on the index for their own reasons; [BÉPO's site](https://bepo.fr/wiki/Accueil)
documents their layout. Every layout trades one thing for another.

## What to keep in mind

- In Ergopti, E is on the left middle finger's home key; U is on the index.
- The author's recorded reasons: E pairs with almost every letter, so on the
  six-key index it would cause more SFBs; the vowel order gives good rolls;
  and the index should not be overloaded.
- The author lists E off the index as a known compromise, not a perfect
  choice.
- All vowels are on the left because the right side has more keys for the
  more numerous consonants.
- Archived files show E on the index was tried in Optim7 versions 27 to 29,
  then dropped; why exactly is not recorded.
- The A I E U order itself came from Optimot; BÉPO has E on the index.
- Analysers do not see everything: v2.1 accepted a slightly worse SFB score
  for a more comfortable C.

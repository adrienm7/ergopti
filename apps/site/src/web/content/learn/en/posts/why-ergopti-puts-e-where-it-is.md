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
    url: https://github.com/adrienm7/ergopti/tree/dev/packages/layout/layouts/docs/history/0_old/ergodox
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Archived Optim7 layout files (ISO)
    url: https://github.com/adrienm7/ergopti/tree/dev/packages/layout/layouts/docs/history/0_old/iso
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

## The reasons the author gives

The fullest explanation is on the Ergopti site's "Autocritiques"
(self-criticism) page. The author starts by admitting the choice looks odd:
E is so frequent that the site's letter-frequency keyboard had to use a
logarithmic scale, or E would have drowned out every other key. Then the page
gives three reasons.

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
page frames the whole layout as a set of compromises: you cannot maximise
every criterion at once.

To see the load on each finger, the analyser reports the left index's share of
presses as {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} and the
left middle finger's as {{data:analysis.ergopti.finger_load_lm.fr_wikipedia_1m}}
on the French sample. See [finger load](term:finger-load) for what these
shares mean.

## Why the vowels are on the left

E's place only makes sense with the vowel split. The "Genèse" (origins) page
describes how the layout was built in three steps:

1. **Split the keys between the hands** to get as much
   [alternation](term:alternation) as possible. Vowels are mostly preceded and
   followed by consonants, so putting all vowels on one side gives a lot of
   hand changes at once. The page notes this idea is not new: Dvorak, BÉPO and
   Optimot all do it.
2. **Put the most used letters on the home row**, and the others on the rows
   that are easiest to reach.
3. **Move letters to cut SFBs and scissors** while getting as many rolls as
   possible. The author calls rolls the priority from the very start.

Why the left side for vowels? On most standard keyboards the right hand has
more keys: its pinky reaches three columns, while the left pinky has one.
Consonants far outnumber vowels, even counting French accented vowels, so they
went to the side with more room.

The page also names the cost. Common shortcuts such as Ctrl+C and Ctrl+V use
consonants that are normally on the left. With consonants moved right, those
shortcuts leave the left hand. The page says Ergopti answers this by putting
copies of these shortcuts on the accented vowels.

## What the archived layout files show

Ergopti began in early 2022 as **Optim7**, a set of variants of
[Optimot](https://optimot.fr), as the origins page recounts. The repository
keeps many Optim7 layout files in `packages/layout/layouts/docs/history/`. Their names and
contents add a few facts:

- In the archived ISO files, E is on the left middle finger's home key in
  every version but three. In versions 27 to 29, the left home row reads
  U A I E, with E on the index.
- The ErgoDox files carry a short note in their names. Version 27 is named
  "EO sur l'index" (E and O on the index). Version 30 is named "Retour à
  AIEU" (back to AIEU).
- Version 1's name records another early choice: "TSRN en SNTR", the right
  home row taken from BÉPO and Optimot's order to Ergopti's.

So the record shows that E on the index **was tried** and then dropped. The
origins page explains the SNTR choice: NT is the most frequent
consonant–consonant pair, and SNTR lets it, and NTR, be typed as rolls.

## What the record does not say

Be clear about the limits of the record:

- **No reason is recorded for the return to AIEU after version 29.** The file
  names say what changed, not why. The reasons above come from the site's
  general explanation of the current layout. They may well explain the
  return, but nothing in the repository links them to that specific change.
- **No measured comparison is recorded** of E on the index against E on the
  middle finger. The SFB, roll and load arguments are the author's reasoning,
  not a published experiment.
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

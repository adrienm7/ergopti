---
type: post
slug: thumbs-that-type-letters
locale: en
title: Thumbs that type letters, from Maltron to Hands Down
summary: On most keyboards both thumbs share one key, the space bar. Lillian Malt put E on a thumb in 1977, and some Hands Down layouts put T, N, H or R there today. A thumb letter takes a busy letter away from the fingers, but thumbs are slow, need a special keyboard, and lose their other jobs.
description: Why Maltron put E on a thumb, why Hands Down variants use a consonant instead, and what a thumb letter does to same-finger pairs and hand balance.
related_terms:
  - thumb-cluster
  - split-keyboard
  - same-finger-bigram
  - hand-balance
  - finger-load
  - home-row-usage
related:
  - post:magic-keys-adaptive-keys-and-combos
  - post:reproducing-lillian-malts-1977-tables
  - post:symbol-layers-for-programmers
  - post:finger-strength-weights
  - article:what-are-ortholinear-and-split-keyboards
  - article:how-to-choose-a-keyboard-layout
keywords:
  - letter on thumb key keyboard layout
  - maltron e on thumb
  - hands down gold t on thumb
  - thumb alpha layout
  - should e be on the thumb
pages:
  - ergopti
  - lab-compare
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Thumbs that type letters'
  - path: docs/research/layouts/maltron.md
    text: 'Maltron is the first layout to put a letter on a thumb'
sources:
  - title: L. G. Malt, Keyboard design in the electronic era (PIRA, 1977), p. 6:6
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    publisher: PCD Maltron
    accessed: 2026-12-21
  - title: L. G. Malt, Keyboard design in the electronic era (PIRA, 1977), p. 6:7 (Tables 6 to 10)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf
    publisher: PCD Maltron
    accessed: 2026-12-21
  - title: Maltron History
    url: https://www.maltron.com/maltron-history.html
    publisher: PCD Maltron
    accessed: 2026-12-21
  - title: The Maltron letter layout advantage
    url: https://maltron.com/the-maltron-letter-layout-advantage.html
    publisher: PCD Maltron
    accessed: 2026-12-21
  - title: Ergonomic keyboard layouts (Malt)
    url: https://deskthority.net/wiki/Ergonomic_keyboard_layouts
    publisher: Deskthority wiki
    accessed: 2026-12-21
  - title: Pressing E with the thumb
    url: https://precondition.github.io/pressing-e-with-the-thumb
    publisher: Precondition
    accessed: 2026-12-21
  - title: Hands Down (home)
    url: https://sites.google.com/alanreiser.com/handsdown/home
    publisher: Alan Reiser (Hands Down)
    accessed: 2026-12-21
  - title: Hands Down Neu
    url: https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
    publisher: Alan Reiser (Hands Down)
    accessed: 2026-12-21
  - title: The Arensito keyboard layout
    url: https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard
    publisher: Håkon Hallingstad
    accessed: 2026-12-21
  - title: Development of the Arensito
    url: https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel
    publisher: Håkon Hallingstad
    accessed: 2026-12-21
  - title: Layout analysis engine (thumb keys)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: One-handed use of Ergopti (French)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/presentation/utilisation_une_main.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Your thumbs are the strongest digits of your hand, yet on a normal keyboard
they share one job: the space bar. A few designers found that wasteful. In
1977 Lillian Malt put the letter `E` under the left thumb. Today, several
Hands Down layouts put a consonant there instead. This post asks why, and what
a letter on a thumb really changes.

## Malt's thumb E

Maltron's own history says the company grew from a meeting between Lillian
Malt and Stephen Hobday, who then ran a small electronics firm, PCD, in
Farnborough. The Maltron keyboard and its letter layout were designed
together. Malt's 1977 paper to the PIRA Eurotype Forum lists six needs for
fast typing. One of them is to "reduce finger movements to a minimum — by placing the most
commonly used letters directly under the ten digits". Ten digits means the
thumbs too.

The Maltron Mark II layout follows that rule. Its home row reads
`A N I S F` and `D T H O R`, and `E`, the most frequent letter in English, is
pressed by a thumb. Space stays on the other thumb. The Deskthority wiki sums
up the idea: `E` occurs next to almost every other letter, so taking it off
the fingers frees them from a lot of conflicts.

Malt backed the design with tables computed on the Kucera and Francis corpus
of American English. In Malt's Table 10, the left thumb takes 10.9 % of all
keystrokes on Maltron, where QWERTY and Dvorak give that thumb nothing. The
paper is direct about the effect: the use of the left thumb "reduces the load
to other fingers", and this factor is "chiefly responsible" for the drop in
same-finger presses and hurdles. In Table 7, the count of single-finger
keying twice in succession falls to 24,826 on Maltron, against 83,700 on
Dvorak and 273,450 on QWERTY, on the same corpus. These are Malt's own
figures, from 1977; we look at how far they can be reproduced in
[another post](post:reproducing-lillian-malts-1977-tables).

The catch is the hardware. Maltron keyboards have a [thumb cluster](term:thumb-cluster),
with several keys under each thumb. A standard keyboard has one space bar.
That is why Maltron remained a niche layout, even though PCD still offers it.

## Hands Down: a consonant, not a vowel

Alan Reiser's Hands Down family starts from Neu, a layout with every letter on
the fingers. Its "thumbs up" variants then put one letter on the thumb
opposite Space: `T` on Gold, `N` on Silver, `H` on Bronze, and `R` on Titanium,
Rhodium and Vibranium.

Reiser explains the general benefit on his home page: putting a letter on a
thumb "helps to balance the load over more fingers, and can greatly reduce the
dreaded same-finger bigram (SFB) problem". He is just as clear about the cost:
"it can be devilishly difficult to learn, and may not be faster for everyone".

Why not `E`, like Malt? Reiser gives two reasons:

1. **Rhythm.** A vowel is the core of a syllable. Moving it to the thumb
   breaks the mental chunking of a word. A consonant sits at the edge of a
   syllable, at a natural break, like the space.
2. **Speed.** "Thumbs are slow", and `EE` is the third most frequent double
   letter in English, which he calls "a speed trap for the slow thumbs".

Each letter choice has its own reason. `T` on Gold keeps a strong syllable
rhythm. `R` on Titanium reduces left-pinky use, making pinky use more balanced
between hands. The best choice, Reiser says, depends on personal preference
and on what you type.

## Arensito: thumbs for everything but letters

Not every thumb-cluster designer wanted a thumb letter. Håkon Hallingstad
designed Arensito around 2000 and 2001 for keyboards like the Kinesis and the
Maltron. He thought each thumb could handle "about 4 keys". But he gave the
thumbs the keys you press before or after any character: Space, Backspace,
Delete, Enter, Tab, Escape, and the modifiers.

His second version moved Control, Alt and Shift from under the palm to the
thumbs, because the first version made him move his whole hand, and AltGr
hurt when he programmed a lot. The thumbs became the home of modifiers and
editing keys, and the eight home-row fingers kept the letters.

This is a real alternative. A thumb that types a letter cannot also hold a
modifier or a [layer](term:layer) key without a [tap-hold](term:tap-hold)
trick, and many split-keyboard users already give their thumbs those jobs.
Precondition's essay on thumb `E` also quotes a user who found that, with `E`
on the thumb, "the rolls don't feel as satisfying".

## What a thumb letter does to the numbers

A thumb letter changes several [metrics](article:typing-metrics-explained) at
once:

- **Fewer same-finger pairs on the fingers.** The letter is gone from a
  finger column, so all its pairs with that column's letters disappear.
- **A new same-thumb pair.** If the letter sits on the same thumb as Space,
  "letter then space" becomes a same-finger pair for that thumb. Malt and
  Reiser both put the letter on the thumb opposite Space, which avoids it.
- **Hand balance moves.** The letter's presses leave one hand's fingers. Our
  analyser reports [hand balance](term:hand-balance) over the finger presses,
  with the thumbs apart, so a thumb letter shows up as a lighter hand.
- **It needs the keys.** On an ISO or ANSI board there is no free thumb key.
  An analyser must either refuse the layout there or count the letter as
  impossible to type.

Ergopti's analyser handles this explicitly. Thumb keys exist only on boards
that have them, such as the Corne, ErgoDox, Moonlander and Kinesis. A letter
on a thumb key takes part in rolls, alternation and redirects like a finger's
key. Two different keys of one thumb in a row count as a thumb same-finger
pair, including the space and a thumb letter on the same thumb. On a board
with no thumb key, the layout is reported as incomplete.

On our English Wikipedia corpus, on the ErgoDox board, Hands Down Neu
measures {{data:analysis.hands_down_neu.sfb.en_wikipedia_1m}} % SFB and Hands
Down Gold {{data:analysis.hands_down_gold.sfb.en_wikipedia_1m}} %. Their hand
imbalance reads {{data:analysis.hands_down_neu.hand_imbalance.en_wikipedia_1m}} %
and {{data:analysis.hands_down_gold.hand_imbalance.en_wikipedia_1m}} %. You can
compare them yourself in the [Lab](page:lab-compare).

## And Ergopti?

[Ergopti](page:ergopti) is built for standard ISO keyboards, so its letters
stay on the fingers. Its version for ErgoDox-type keyboards uses the thumbs
the Arensito way: Shift, Caps Lock and Tab can move under the thumbs, which
frees the left edge for copy, paste and cut keys. That is a choice for
one-handed shortcuts, not for letters.

## What to take away

- Malt put `E` on a thumb in 1977 to take the busiest letter off the fingers,
  and the paper's tables credit the thumb with most of Maltron's drop in same-finger
  presses.
- Hands Down puts a consonant there instead, for rhythm and because thumbs are
  slow on double letters.
- Arensito shows the other path: thumbs for modifiers and editing keys.
- A thumb letter cuts finger SFBs but needs a thumb cluster, is hard to
  learn, and takes the thumb away from other jobs. Try it only if your
  keyboard has the keys and you accept the learning curve.

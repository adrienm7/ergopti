---
type: post
slug: row-stagger-canary-apt-angle-mod
locale: en
title: 'Row stagger is not a bug: Canary, APT and the Angle Mod'
summary: Most keyboards have shifted rows. Some layouts treat that shift as a flaw to fix with the Angle Mod; Canary also uses it, putting letters on keys the shift brings closer. Our analyzer shows a layout and its mirror only measure the same on a grid board, so a layout made for one board may not suit another.
description: How Canary and APT design for row-staggered keyboards, what the Angle Mod changes, and why a layout scores differently on ISO and ortholinear boards.
related_terms:
  - row-stagger
  - angle-mod
  - ortholinear-keyboard
  - iso-keyboard
  - columnar-stagger
  - travel-distance
related:
  - post:why-colemak-dh-moved-d-and-h
  - post:testing-a-layout-analyser
  - article:what-are-ortholinear-and-split-keyboards
  - article:what-is-keyboard-layout-optimisation
keywords:
  - angle mod keyboard layout
  - canary keyboard layout
  - row stagger vs ortholinear layout
  - apt keyboard layout angle mod
  - should i use angle mod
pages:
  - lab-compare
  - ergopti
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Row stagger is not a bug: Canary, APT and the Angle Mod'
  - path: packages/layout/layouts/docs/research/canary.md
    text: Make good use of row stagger.
sources:
  - title: Canary README
    url: https://raw.githubusercontent.com/Apsu/Canary/main/README.md
    publisher: Apsu/Canary (AKL community)
    accessed: 2026-12-21
  - title: APTv3 Layout README
    url: https://raw.githubusercontent.com/Apsu/APT/main/README.md
    publisher: Apsu/APT
    accessed: 2026-12-21
  - title: 'Ergonomic Keyboard Mods: Angle Mod'
    url: https://colemakmods.github.io/ergonomic-mods/angle.html
    publisher: ColemakMods
    accessed: 2026-12-21
  - title: Gallium README
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/README.md
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-21
  - title: Gallium Kanata configuration
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/Kanata/Gallium.cfg
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-21
  - title: Layout analysis engine (Model, keyboards)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Informations sur la disposition Ergopti (changelog, version 2.0)
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Almost every laptop and desktop keyboard has rows that slide to the right as
you go down. That [row stagger](term:row-stagger) comes from typewriters. Some
layout designers see it as a flaw and fix it with a change of fingering. Others
also use it: a few keys end up closer to your fingers than on a grid. This post
looks at two English layouts that do both, and at what our analyzer sees when
you change the board.

## Two ways to read the stagger

Put your left fingers on the home row and reach down. On a row-staggered board,
the bottom row has moved half a key or more to the right. Your left hand must
bend outward to press the "correct" key, and your right hand reaches a little
inward. The two hands do different movements for the same row.

There are two honest reactions:

1. **Undo the problem.** Change which finger presses which bottom-left key, so
   the left hand gets back a straighter wrist. That is the idea of the
   [Angle Mod](term:angle-mod), popularized by Colemak users.
2. **Use the shape.** If the stagger brings some keys closer, put useful
   letters on them.

The layouts below do both. They come from the Alternate Keyboard Layouts (AKL)
community, where designers publish their reasoning in their README files.

## Canary: designed for the stagger, with the Angle Mod built in

Canary is an English layout made jointly by members of the AKL community and
published in the `Apsu/Canary` repository. It ships in two official forms: a
row-staggered version meant to be used with the Angle Mod, and an
[ortholinear](term:ortholinear-keyboard) version for grid boards.

The README is unusually clear about stagger. It calls some of its effects
negative and some positive. The positive part is about the keys around each
index finger's home key:

```text
 T    N
D G  M H
```

Because the bottom row is shifted, the bottom key next to `T` (where `G` sits)
and the one next to `N` (where `M` sits) are a short reach from the index home
keys. The README says the distance "is much lower than if the rows weren't
staggered", so Canary puts medium-frequency letters there. `D` and `H` go on
"the stronger of the two bottom row positions", like Colemak-DH, where the
index can curl in a little. The keys the README calls the hardest to reach on
row stagger, QWERTY's `B` and `Y` places, get the rarest letters, `Q` and `Z`.

The other half is the Angle Mod. The README insists on it in strong words: "It
is very very important for you to use the Angle Mod fingerings on Canary. All
of the heavy optimization completely depends on it." Its fingering is the one
the [Angle Mod](term:angle-mod) term describes: ring finger on QWERTY `Z`,
middle on `X`, index on `C` and `V`.

The ortholinear version is not just the same letters on a grid. On a grid
board, the "pocket" keys are no longer close, so `G` and `M` move up to the
home row and other inner keys rotate. In other words, the Canary group treated
the board as part of the design. A letter that is well placed on one board is
not automatically well placed on another.

## APT: keep the columns, move the letters

APTv3, by Apsu, starts from two older layouts, MTGAP and CTGAP. Its README has a
short section on the Angle Mod that explains the mechanics very plainly. On a
row-staggered board, the bottom-left keys "can be difficult to press with the
same fingers used for the home/top row in the same columns". The mod
"rotates the first 5 letters in the bottom row left by 1 spot", and the leftmost
letter wraps round to QWERTY's `B` place.

The key sentence follows: you also change the fingers you use, "so the
SFB/column relationships are maintained". APTv3's base and angle-modded forms
show it:

```text
Base:                    Angle Mod:
w g d f b  q l u o y     w g d f b q l u o y
r s t h k  j n e a i      r s t h k j n e a i
x c m p v  z , . ' /       c m p v x z , . ' /
```

In the angle form, `c` is pressed by the ring finger, `m` by the middle finger,
and `p`, `v` and `x` by the index. Each letter stays on the finger that had it
before. So the list of letters that share a finger does not change, and neither
do the [same-finger bigrams](term:same-finger-bigram). What changes is how far,
and in which direction, the hand moves to reach them.

That is the elegant part of the Angle Mod. It is a fix for the wrist that costs
nothing in the same-finger statistics. It is also why an analyzer must know the
fingering. Read with the old fingering, an angle-modded layout looks broken.

## Other designers publish one variant per board

The same reasoning shows up elsewhere. Gallium, another AKL layout, has a
"Rowstag" and a "Colstag" version. Its README says the variants are "simply a
preference that may be slightly better on their respective keyboard types",
and that either works on either board. Its Kanata file also holds angle-modded
versions for row-staggered ANSI boards.

None of this answers "which board is best". It answers a narrower question:
which board was this layout tuned for? A good README says so.

## What our analyzer sees when the board changes {#what-our-analyser-sees-when-the-board-changes}

The analysis engine behind [Ergopti Lab](page:lab-compare) places every key on
the real geometry of a board. It knows an ISO board, an ANSI board, an
`ortho` board (the ISO geometry with the stagger removed) and an `iso_angle`
fingering: `Z` by the ring finger, `X` by the middle, `C` by the index. A
library layout made for the Angle Mod, such as Canary, is analyzed with that
fingering when you pick ISO.

::demo{name="keyboard-geometry-switcher"}

The engine's property tests include two checks that show what stagger really
changes. They are described in the post on
[testing a layout analyzer](post:testing-a-layout-analyser).

- **The mirror test.** Flip a 30-key layout left to right. On the ortholinear
  board, the layout and its mirror measure the same on every metric except the
  left-hand shortcuts, with the hands swapped. On ISO, only the
  [travel distance](term:travel-distance) and the same-finger travel move. The
  stagger is not symmetric, so the mirrored layout travels differently.
- **The row-swap test.** Swap the top and bottom rows. Every finger-class
  metric stays the same: same-finger bigrams and skipgrams, rolls, alternation,
  redirects and finger loads. Only the metrics that read the geometry can see
  the change.

Put together, these tests say something simple. Stagger does not change which
finger types what. It changes how far and in which direction each finger
travels. A score built mostly on finger classes will barely notice the board.
A score that measures distance will.

## Ergopti on ISO: a comfort change the counts do not see

[Ergopti](page:ergopti) is a French and English layout designed for full ISO
keyboards. Its version 2.0 is a good example of the row-swap test in real
life. The change was simple: the top and bottom rows of the right hand
swapped places. It moved 8 keys.

The changelog is frank about it. The change does not even lower the SFB rate,
because each finger keeps the same keys. It was made for comfort: `TH`
and `SH` became much more comfortable on ISO, `ND` too, and `M` moved closer to
`P`. The reason given is finger length. The middle and ring fingers are long,
so they reach the top row more easily than the bottom row. The index is a bit
shorter, so the bottom row suits it better. For the same reason, the extended
version's ★ key sits on the left index in the bottom row, not the top.

So Ergopti's designer made a change that the same-finger counts could not
reward, because it was about the shape of the hand on one kind of board. That
is the same kind of reasoning as Canary's pockets, applied to French and
English on ISO.

## So, stagger or ortho?

There is no single answer, and the designers above do not claim one. A few
practical points follow from their READMEs and from the tests:

1. **Check which board a layout was tuned for.** Canary row-stagger expects the
   Angle Mod; its ortho version is a different arrangement.
2. **Check the fingering.** An angle-modded layout typed with the old fingering
   loses what it was optimized for, according to Canary's README.
3. **Do not compare distances across boards.** The same layout travels
   differently on ISO and on a grid, as the mirror test shows.
4. **Expect finger-class metrics to travel well.** Same-finger bigrams, rolls
   and finger loads do not depend on stagger, so they compare fairly across
   boards with the same fingering.

If you switch between a laptop and a split board, try your layout on both
boards in the Lab before you decide. The
[ortholinear and split keyboards](article:what-are-ortholinear-and-split-keyboards)
article explains the hardware side.

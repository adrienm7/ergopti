---
type: post
slug: keeping-shortcuts-on-the-left
locale: en
title: Keeping Ctrl+Z, X, C and V on the left hand
summary: Undo, cut, copy and paste sit under the left hand on QWERTY, so the right hand can stay on the mouse. Colemak and Ergo-L keep them there, Halmak moves them, and Ergopti and Hands Down found other ways. Keeping shortcuts costs some freedom in letter placement, and we measure it.
description: How Colemak, Halmak, Ergo-L, Hands Down and Ergopti treat the Ctrl+Z, X, C and V shortcuts, what each gives up, and how our shortcut metric scores it.
related_terms:
  - keyboard-layout
  - modifier-key
  - colemak
  - ergo-l
  - combo
  - tap-hold
related:
  - post:why-colemak-dh-moved-d-and-h
  - post:generated-or-hand-made-layouts
  - post:magic-keys-adaptive-keys-and-combos
  - post:how-ergopti-scores-a-layout
  - post:testing-a-layout-analyzer
  - article:how-to-choose-a-keyboard-layout
keywords:
  - keyboard layout keep ctrl c ctrl v
  - colemak shortcuts zxcv
  - alternative layout copy paste shortcuts
  - one handed shortcuts left hand mouse
  - halmak shortcuts problem
pages:
  - ergopti
  - ergoptia
  - lab-compare
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Shortcuts: keeping Ctrl+Z, X, C, V on the left'
  - path: packages/layout/layouts/docs/research/colemak.md
    text: 'Colemak is the clearest example of designing under a migration constraint.'
sources:
  - title: Colemak, Easy to learn (Compatible shortcuts)
    url: https://colemak.com/Easy_to_learn
    publisher: Colemak
    accessed: 2026-12-22
  - title: Colemak FAQ
    url: https://colemak.com/FAQ
    publisher: Colemak
    accessed: 2026-12-22
  - title: Halmak keyboard layout README
    url: https://raw.githubusercontent.com/kaievns/halmak/master/README.md
    publisher: Nikolay Nemshilov (Halmak)
    accessed: 2026-12-22
  - title: keyboard-genetics src/genome.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/genome.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-22
  - title: In Search of the Ultimate Keyboard Layout
    url: https://jwulf.github.io/blog/2019/11/ultimate-keyboard
    publisher: Josh Wulf
    accessed: 2026-12-22
  - title: Présentation (Ergo-L)
    url: https://ergol.org/presentation/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Hands Down Neu
    url: https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
    publisher: Alan Reiser (Hands Down)
    accessed: 2026-12-22
  - title: One-handed use of Ergopti (French)
    url: https://github.com/adrienm7/ergopti/blob/30acefd8fc2f3f7e715001fbbc42da284f3fa21c/apps/site/src/web/routes/ergopti/presentation/utilisation_une_main.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti genesis and sources (French)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Study of the public keyboard layout analysers (section 17, Shortcut letters)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysers/report.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Layout analysis engine (Metrics, shortcut_left)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Most people hold the mouse in the right hand. On QWERTY and AZERTY, that works well with
the most common shortcuts: Ctrl+Z, X, C and V are all on the left side, under the left
hand. Select a word with the mouse, press Ctrl+C with the left hand, move, press Ctrl+V.
A new layout that moves those letters breaks this habit. Designers have answered in very
different ways.

## Why the left hand matters

A shortcut uses the letter of the layout, not its position. If your layout
puts `C` on the right hand, Ctrl+C moves to the right hand too, and the right
hand has to leave the mouse. Ergopti's site describes the round trip: the
right hand moves from the mouse to the keyboard, types, then goes back to the
mouse. A good layout, it says, lets you do many common actions with the left
hand alone, "without letting go of the mouse".

The trouble is that the letters `Z`, `X`, `C` and `V` also matter for typing.
Freezing them in place removes freedom from the designer. The question is how
much that freedom is worth.

## Colemak: keep them where they are

Colemak, released in 2006, made learnability a central goal. Its "Easy to
learn" page lists compatible shortcuts first: Ctrl+Z, X, C, V, B, W and A on
Windows, and Command+Z, X, C, V, B, Q, M and H on the Mac, all stay in their
QWERTY places. Colemak's FAQ explains why, in its critique of Dvorak: "It's not
comfortable to use Ctrl-Z/X/C/V shortcuts with the left hand while holding the
mouse with the right hand. Colemak conserves those shortcuts in their QWERTY
positions."

The cost shows elsewhere. With the bottom-left row fixed, other letters had to
go around it. Colemak's `D` and `H` in the center columns later became its most
criticized choice, and Colemak Mod-DH moved them
([why Mod-DH moved D and H](post:why-colemak-dh-moved-d-and-h)). The
constraint did not cause that alone, but it narrowed the options.

## Halmak: shortcuts not protected

Halmak was produced by a genetic algorithm in its author's `keyboard-genetics`
project, and its README calls it "an AI designed keyboard layout". Shortcuts
were not a rule of the search: the generator's current file even locks `C`
onto QWERTY's `V` key. In the README's Karabiner mapping, the QWERTY `C` key
types `v`, the `V` key types `c`, and `x` moves to the right hand, onto
QWERTY's comma key.

Josh Wulf, a developer who switched to Halmak, described the result in 2019.
The Mac version kept QWERTY shortcut positions in some apps but not in
others, so in Chrome and VS Code "the shortcut changes", because Halmak swaps
`C` and `V`. He forked the layout to make shortcuts consistently Halmak, and
noted that Cmd-X became awkward. His comment: "I bet that the AI wasn't
requested to optimize for that." A metric that never sees shortcuts cannot
protect them ([generated or hand-made layouts](post:generated-or-hand-made-layouts)).

## Ergo-L: keep them on the left, not in place

Ergo-L, a French and English layout, states on its presentation page that the
usual Ctrl-Q, A, S, Z, X, C and V shortcuts have become "indispensable" when
the right hand holds the mouse. It notes that Dvorak was finished long before
office software spread, and so ignores them. Ergo-L follows the Colemak and
Workman approach, with one freedom: `C` moved to improve letter sequences, but
Ctrl+C can still be typed with the left hand alone.

This is a middle way. The rule is not "same key as QWERTY" but "still on the
left hand". It keeps the habit of one-handed shortcuts while giving the
optimizer a little room.

## Hands Down: take shortcuts off the letters

Alan Reiser's Hands Down layouts solve the problem with firmware. On a
programmable keyboard, the Neu page lists command combos for undo, cut, copy,
paste, select all and find, each typed by pressing two keys together. The
shortcut no longer depends on where `Z`, `X`, `C` or `V` sit, so the letters can
go wherever typing wants them ([more on combos](post:magic-keys-adaptive-keys-and-combos)).
The price is a keyboard that runs such firmware.

## Ergopti: shortcuts on other keys

[Ergopti](page:ergopti) puts its vowels on the left hand, so the consonants of
the classic shortcuts went right. Its author saw the problem from the start,
and solved it by duplicating the shortcuts on the accented vowels. Ctrl+X,
Ctrl+C, Ctrl+V and Ctrl+Z stay on the left: they are typed as Ctrl+Ê, Ctrl+É,
Ctrl+À and Ctrl+È, all under the left hand.

Two more options sit on top. Ergopti's ErgoDox version suggests dedicated copy, paste,
cut and Alt+Tab keys on the left edge, since those keyboards can move Shift, Caps Lock
and Tab under the thumbs. On standard ISO keyboards, the [Ergoptia](page:ergoptia) app
uses [tap-hold](term:tap-hold): a quick tap on left Shift sends Copy. On Windows and
Linux {{data:platforms.ergoptia.linux.badge}}, left Ctrl sends Paste and Tab goes to the
previous window, like Alt+Tab; on a Mac, Fn sends Paste. Held down, Shift and Ctrl keep
their normal role.

## How we score shortcuts

Ergopti's analyzer has a metric for this, `shortcut_left`. Each letter from A
to Z gets a usefulness score from 1 to 10, and each key an ease score. The
metric is the sum of usefulness × ease for each shortcut letter, over the sum
of usefulness. A letter on the right hand counts 0. When a layout defines its
own layer for Ctrl or Command shortcuts, the analyzer reads that layer instead
of the letters.

The usefulness scores are an editorial estimate, and the study that set them
says so: no published study counts how often people use each shortcut. They
are ordered by how universal each shortcut is. `C`, `V`, `X` and `Z` get 10;
`A` and `S` (select all, save) get 8; find, redo, new tab and close get 6; and
so on down to `J` and `M` at 1.

Here is how some layouts read on that metric, on the English Wikipedia sample,
except Ergo-L and Ergopti, on the French one:

| Layout  | `shortcut_left`                                         |
| ------- | ------------------------------------------------------- |
| QWERTY  | {{data:analysis.qwerty.shortcut_left.en_wikipedia_1m}}  |
| Colemak | {{data:analysis.colemak.shortcut_left.en_wikipedia_1m}} |
| Dvorak  | {{data:analysis.dvorak.shortcut_left.en_wikipedia_1m}}  |
| Ergo-L  | {{data:analysis.ergol.shortcut_left.fr_wikipedia_1m}}   |
| Ergopti | {{data:analysis.ergopti.shortcut_left.fr_wikipedia_1m}} |

The metric's weight in the global score is small,
{{data:analysis.weights.shortcut_left}} points per percentage point. It is
meant to tip a close comparison, not to decide it. It is also the one metric
our property tests expect to change when a layout is mirrored left to right
([how we test the analyzer](post:testing-a-layout-analyzer)), because the
whole point is that the left hand is not the right one.

## What to take away

- Shortcuts follow letters, so moving `Z`, `X`, `C` and `V` moves undo, cut,
  copy and paste.
- Colemak keeps them in place; Ergo-L keeps them on the left; Halmak moves
  them, and a user noticed.
- Hands Down and Ergopti take the shortcuts off the letters, with combos or a
  Ctrl layer on other keys.
- If you use the mouse a lot, check where your shortcuts land before you
  switch. You can compare layouts in the [Lab](page:lab-compare).

---
type: post
slug: ergopti-known-compromises-in-key-placement
locale: en
title: "Ergopti's known compromises in key placement"
summary: No layout can win on every measure at once, and Ergopti's author lists its weak spots himself. K sits far away on ISO keyboards, Q and Z need a pinky stretch, and J and W get spots some would give to other letters. Swapping À and È made two AltGr symbols less logical.
description: The key placements the Ergopti author openly lists as compromises, K, Q, Z, J, W, À and È, and the reasons given for each one.
related_terms:
  - lateral-stretch-bigram
  - alternation
  - pinky-load
  - iso-keyboard
  - altgr
  - repeat-key
related:
  - post:why-ergopti-puts-e-where-it-is
  - post:ergopti-remaining-same-finger-bigrams
  - post:what-ergopti-is-not-built-for
  - post:what-ergopti-plus-adds
  - post:how-the-ergopti-layout-was-built
keywords:
  - ergopti flaws
  - ergopti review
  - keyboard layout compromises
pages:
  - ergopti
  - ergopti-benchmarks
history:
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'L’importance des compromis'
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'Alternance des mains non maximale'
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'Manque de logique pour certains placements'
sources:
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The Ergopti site has a page its author titled "Autocritiques": self-criticism.
It opens with a plain admission. You cannot maximise several measures at once.
Ergopti beats most layouts on many points, but it is far from perfect.
Designing a layout is a matter of compromise: choices had to be made to push
each criterion up without hurting the others too much.

Sometimes every possible spot for a key is bad, and you have to pick the least
bad one. So Ergopti has flaws, and the page lists the main ones. This post
gathers those about **where keys sit**. The most visible one, E on the middle
finger, has its own post:
[Why Ergopti puts E on the middle finger](post:why-ergopti-puts-e-where-it-is).
The same-finger pairs that remain are in
[The same-finger bigrams Ergopti still has](post:ergopti-remaining-same-finger-bigrams).

## Distances that are not ideal

### K is far away on ISO keyboards

K is very rare in French and not very common in English. Even so, it sits
quite far away on an [ISO keyboard](term:iso-keyboard), right in the middle of
the keyboard. English uses it in pairs such as SK and CK. On an ErgoDox-style
keyboard the problem shrinks, especially on concave keyboards like the Kinesis
Advantage or the Glove80.

### Q and Z need a pinky stretch

Q and Z could also be criticised. They need the right pinky to stretch,
because they are on a different column from its resting one. Z is very rare,
and the shortcut Ctrl + Z can be typed with the left hand, so this is not
really a problem.

### J may seem too well placed

Some will say J is too well placed: it has an excellent spot on the left
index, yet it is one of the rarest letters in both French and English.

It was put there with [Ergopti+](post:what-ergopti-plus-adds) in mind, which
was planned from the start as an extension of the layout. This spot for J
makes it easy to add new features to the layout. There is no need to create a
whole new layout to use them, and it has no downside.

The magic key ★ of Ergopti+ is on that spot also because it is on the same
column as U. That avoids as many
[same-finger bigrams](term:same-finger-bigram) as possible when the key acts
as a [repeat key](term:repeat-key): double consonants are very rarely
followed by U.

## Hand alternation that is not maximal

In theory, W should be on the right side of the keyboard, because it is often
next to a vowel and Ergopti's vowels are on the left. A letter that sits next
to vowels belongs on the other hand for
[alternation](term:alternation).

But putting W on the left index gives it an excellent spot without adding any
same-finger bigram on that finger. The distance from fingers to keys goes
down, and very comfortable [rolls](term:roll) for English appear, notably with
O: WO and OW.

## Some placements that lack logic

À used to be above A, and È below E. That was logical: the A with the A, the E
with the E. On top of that, AltGr + È gave `\`, as a mirror of AltGr + É,
which gives `/`, while AltGr + À gave `` ` ``.

Since then, À and È have been swapped. Ergopti+ uses À a lot, so it had to go
under a strong finger instead of the pinky. The [AltGr](term:altgr) symbols,
however, stayed where they were, because `\` is used more often than `` ` ``,
in particular in LaTeX. The result is a less logical placement of the AltGr
characters on these two keys.

## Check the trade-offs yourself

These are the author's own judgements. You can weigh them against measured
numbers on [the Ergopti benchmarks page](page:ergopti-benchmarks), next to
other layouts on the same texts.

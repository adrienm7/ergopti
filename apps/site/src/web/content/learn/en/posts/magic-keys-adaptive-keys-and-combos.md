---
type: post
slug: magic-keys-adaptive-keys-and-combos
locale: en
title: Magic keys, adaptive keys and combos against SFBs
summary: Every layout keeps a few same-finger pairs that no letter swap can remove. Some designers fix them with keyboard logic instead, such as a key that changes its output after certain letters, or two keys pressed together. This post compares Hands Down, Focal and Ergopti+, and what these tricks cost.
description: How Hands Down's adaptive keys, Focal's TH combo and Ergopti's ★ key remove leftover same-finger bigrams, and what they cost in learning and software.
related_terms:
  - magic-key
  - repeat-key
  - combo
  - same-finger-bigram
  - same-key-repeat
  - keyboard-firmware
related:
  - post:what-ergopti-plus-adds
  - post:ergopti-known-compromises-in-key-placement
  - post:how-we-measure-sfb
  - post:thumbs-that-type-letters
  - article:what-are-keyboard-layers
  - article:what-is-a-hotstring
keywords:
  - magic key keyboard layout
  - adaptive keys hands down
  - repeat key same finger bigram
  - keyboard combos qmk th
  - how to remove sfb without changing layout
pages:
  - ergoptia
  - ergoptia-features
  - ergopti
  - lab-compare
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Magic keys, adaptive keys and combos'
  - path: packages/layout/layouts/docs/research/hands-down.md
    text: 'Adaptive Keys to fix the remaining SFBs and scissors.'
sources:
  - title: Hands Down Neu
    url: https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
    publisher: Alan Reiser (Hands Down)
    accessed: 2026-12-22
  - title: Hands Down, More Variations (Polyglot)
    url: https://sites.google.com/alanreiser.com/handsdown/home/more-variations
    publisher: Alan Reiser (Hands Down)
    accessed: 2026-12-22
  - title: Focal keyboard layout README
    url: https://raw.githubusercontent.com/Keyhabit/Focal-keyboard-layout/main/README.md
    publisher: Keyhabit (Focal)
    accessed: 2026-12-22
  - title: Combos
    url: https://docs.qmk.fm/features/combo
    publisher: QMK Firmware documentation
    accessed: 2026-12-22
  - title: Repeat Key
    url: https://docs.qmk.fm/features/repeat_key
    publisher: QMK Firmware documentation
    accessed: 2026-12-21
  - title: Ergopti genesis and sources (French)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti self-criticism (French)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergoptia site texts (English locale)
    url: https://github.com/adrienm7/ergopti/blob/30acefd8fc2f3f7e715001fbbc42da284f3fa21c/apps/site/src/web/routes/ergoptia/locales/en.js
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Magic and repeat keys in the layout model
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/format/docs/magic-and-repeat-keys.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Move letters around as long as you like: some
[same-finger bigrams](term:same-finger-bigram) always stay. A letter like `E`
pairs with almost everything, so it shares a finger with something. A growing
group of designers stopped fighting this with letter swaps alone. They let the
keyboard itself change what a key types, based on the letter typed just
before it, or when two keys are pressed together. This post looks at three
versions of that idea and at what they cost.

## The leftovers no swap can fix

Every serious layout author publishes a list of the pairs they could not
remove. Ergopti's author names `CT` and `PT` in French and `EO`/`OE` in English
([the full story](post:ergopti-known-compromises-in-key-placement)). Hands Down's
author, Alan Reiser, writes that the `AU` and `EO` vowel pairings cause around
a third of all same-finger bigrams in the Hands Down Neu family, and that he
kept them on purpose: swapping them would lose comfortable inward rolls for a
small gain.

So the trade is real. Moving a letter to kill one pair creates another pair
somewhere else. Keyboard logic offers a way out: keep the letters where they
are, and change what one key types in the one context where it hurts.

There are three main tools, each with its own glossary entry:

- A [repeat key](term:repeat-key) types the previous character again.
- A [magic key](term:magic-key) types something that depends on the previous
  letters.
- A [combo](term:combo) is two keys pressed together that act as a new key.

## Hands Down: adaptive keys and H combos

Hands Down is a family of English layouts designed first for small split
keyboards running programmable [keyboard firmware](term:keyboard-firmware),
with versions for ordinary keyboards too. Reiser
states that the layouts "do not try to optimize for any single statistical
measure", and that Neu works well on its own, without the "Smart Keyboard"
features. Those features are optional extras on top.

**Adaptive keys** change the second key of a rare pair into a frequent one.
On Neu, `A` and `U` share a finger, while `H` sits on another finger of the
same hand. `AH` is rare in English, because `H` seldom follows a vowel. So when
you roll `A` then `H`, the keyboard sends `AU` instead. The `AU` same-finger
bigram disappears, and you type a comfortable roll. The rule only works
because the replaced pair is much rarer than the one it produces.

**H-digraph combos** go further. `TH`, `SH`, `CH`, `WH`, `GH` and `PH` are each
typed by pressing two keys at once. Reiser writes that these
combos remove about 80 % of the `H` presses on the right pinky, the weak spot
of Neu, where `HE`, `HI` and `THE` were his "Achilles heel". The same page also
lists command combos for undo, cut, copy and paste.

For French, the Polyglot page proposes combos on the home row: `IE` gives `é`,
`EO` gives `è`, `IO` gives `ê`, `OA` gives `à` and `SN` gives `ç`. It is one more
answer to the accent problem, next to dead keys and direct accents
([what French needs](post:what-french-needs-from-a-layout)).

## Focal: one combo for one bigram

Focal is a 30-key English layout published by the GitHub user Keyhabit. Its
README is short, but it makes one firmware suggestion: to boost inward rolls,
either reverse the `TH` bigram (typing `HT` gives `TH` and the other way round),
or add an `HG` or `MD` combo that outputs `TH`. The same README admits the `FY`,
`CY` and `WY` same-finger pairs and says they are easy to type with another
finger instead.

The lesson is small and useful: a single rule can fix the single most
frequent problem pair, without touching any other key.

## Ergopti+: the ★ key and the comma

Plain [Ergopti](page:ergopti) is a normal layout that any operating system can
install. Ergopti+ is its extended version, run by the
[Ergoptia](page:ergoptia) app. Its ★ key sits where plain Ergopti has `J`.

The ★ key has two jobs, decided as you type:

1. If the letters before it form a known abbreviation, ★ expands it, like a
   [hotstring](article:what-is-a-hotstring).
2. Otherwise, ★ types the previous letter again. A double letter such as the
   `ll` in « belle » then takes two different fingers.

A double letter is not a same-finger bigram in most analyzers: it is a
[same-key repeat](term:same-key-repeat). But the same finger still presses
twice in a row, and the ★ key spreads that work out. The author put ★ in the
`U` column on purpose: doubled consonants are rarely followed by `U`, so using
★ as a repeat key creates almost no new same-finger pair.

The comma does a similar job for the remaining pairs. The Ergoptia site
describes it as a "super dead key" that removes the last same-finger bigrams,
with the `É`, `È` and `Ê` keys handling them on the left side. It also uses
comma rules for rare letters, such as `,` then a vowel for `j`. The author
says the repeat-key idea comes from English-language layouts, and that
rewriting adjacent key combinations with AutoHotkey comes from the Boo layout.
That is how Ergopti+ gets `CH`, `WH` and `OW`/`WO` as rolls.

On our [corpus](term:corpus) of French Wikipedia, plain Ergopti measures
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}} SFB and Ergopti+
{{data:analysis.ergopti_plus.sfb.fr_wikipedia_1m}}. On English Wikipedia the two read
{{data:analysis.ergopti.sfb.en_wikipedia_1m}} and
{{data:analysis.ergopti_plus.sfb.en_wikipedia_1m}}. These figures read only where the
keys are: the repeats of ★ and the rules of the comma are not counted in them, so they
do not show all that Ergopti+ removes. More detail is in [what Ergopti+
adds](post:what-ergopti-plus-adds).

## What these tricks cost

None of this is free. Each tool moves some of the work from your fingers to
your memory and to software.

- **Software or firmware.** Adaptive keys and combos need a keyboard that runs
  QMK, ZMK or similar firmware. Reiser calls them "smart keyboard" features,
  not strictly part of Hands Down, though the layouts were designed with them
  in mind. Ergopti+ needs the Ergoptia app running on the computer. A plain
  layout file cannot hold any of these rules.
- **Timing.** A combo must tell "two keys together" apart from "two keys in a
  row". QMK, for example, waits 50 ms by default for the second key of a combo.
  Typing fast rolls on combo keys can misfire until you adjust that window.
- **Learning.** You have to remember that `A` then `H` gives `AU`, or that the
  comma does something special before a vowel. The reward comes only once the
  rules are automatic.
- **Portability.** On another computer without your firmware or app, the
  rules are gone. The base layout must still be usable alone, which is why
  Hands Down and Ergopti both work without them.

## What an analyzer can count

Most [layout analyzers](term:layout-analyzer) read a fixed map from keys to
characters. They cannot see a key whose output depends on context, or a
non-standard Shift pair. Reiser writes it plainly: "The analyzers can't
handle advanced features like home row mods, combos, and adaptive keys." He
also notes that his same-finger figures are
approximated from the Colemak-DH analysis tool, which cannot handle his
non-standard Shift bindings, so he combined several runs to estimate them
([how to read such numbers](post:reading-a-layout-readme-critically)).

Ergopti's analyzer now models repeat and magic keys directly. A layout can
declare a repeat key (type the last character again, or the one before it)
and magic tables of rules of the form "after this text, this key types that".
The rules may look back at most two characters, which is all the
[bigram and trigram](term:n-gram) tables of a corpus can tell. The analyzer
then chooses, for each pair, whether the context key is the better way to
type it. The press of the magic or repeat key counts like any other key, so
[SFB](post:how-we-measure-sfb), rolls and heatmaps include it. A shown-only
metric gives the share of characters typed through such keys.

Combos pressed at the same moment are a different case, and this post makes
no claim that the analyzer measures them. If a layout's score depends on
combos, read its numbers with that in mind.

## What to take away

- Keyboard logic can remove same-finger pairs that no letter swap can, by
  changing one key's output in one context.
- Hands Down uses adaptive keys and H combos; Focal suggests one `TH` combo;
  Ergopti+ uses a repeat-and-expand ★ key and a comma with rules.
- The price is software, timing, memory and portability. The base layout
  should stay good without the tricks.
- Compare layouts with and without these features separately. You can try
  both versions of Ergopti in the [Lab](page:lab-compare).

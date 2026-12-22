---
type: post
slug: symbol-layers-for-programmers
locale: en
title: Symbols for programmers, a layer that needs its own design
summary: Brackets, operators and quotes follow different patterns from letters, so a symbol layer is best designed as its own problem, with its own texts and rules. This post looks at how Arensito, the French AFNOR standard and Ergopti placed their symbols, and how we measure them on code.
description: How Arensito, the AFNOR AZERTY and Ergopti placed programming symbols on their own layer, and why that layer needs its own corpus and rules.
related_terms:
  - symbol-layer
  - altgr
  - layer
  - corpus
  - character-frequency
  - afnor-azerty
related:
  - post:ergopti-altgr-symbols-and-direct-numbers
  - post:the-afnor-2019-azerty-standard
  - post:corpora-decide-layouts
  - post:thumbs-that-type-letters
  - article:what-are-keyboard-layers
  - article:how-to-make-a-custom-keyboard-layout
keywords:
  - keyboard layout for programming
  - where to put brackets on a keyboard layout
  - symbol layer programming
  - altgr layer symbols
  - best layout for coding symbols
pages:
  - ergopti
  - ergoptia-features
  - lab-compare
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Symbols for programmers: a layer is its own optimisation'
  - path: docs/research/layouts/arensito.md
    text: 'It places symbols by what follows them'
sources:
  - title: The Arensito keyboard layout
    url: https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard
    publisher: Håkon Hallingstad
    accessed: 2026-12-22
  - title: Development of the Arensito
    url: https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel
    publisher: Håkon Hallingstad
    accessed: 2026-12-22
  - title: Dossier de presse « Clavier informatique » (2 April 2019)
    url: https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
    publisher: AFNOR
    accessed: 2026-12-22
  - title: Ergopti genesis and sources (French)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergoptia site texts (English locale)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergoptia/locales/en.js
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Analyser corpora (code_javascript, code_python, code_rust)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/corpora.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Corpus licence register
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/corpus/catalog/common/register.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Layout analysis engine (Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Letters get all the attention in layout design. But if you write code, you
type `{`, `(`, `=`, `;` and `"` all day, and on most layouts they sit in awkward
corners. Placing them well is a different job from placing letters: the
texts are different, the patterns are different, and the rules of thumb
change. Three very different projects reached the same idea: treat the
[symbol layer](term:symbol-layer) as its own design problem.

## Why symbols are a separate problem

Symbols do not behave like letters. Which ones you type depends heavily on
what you write. Arensito's author, for one, kept `,`, `.`, `"` and `'`
unshifted because ordinary text uses them often, and measured the other
symbols on code. So the [corpus](term:corpus) you measure on decides a lot: a
layout tuned on a text that never uses `{` can place it anywhere
([corpora decide layouts](post:corpora-decide-layouts)).

Symbols also live on a different [layer](term:layer) on most layouts, behind
Shift or [AltGr](term:altgr). That gives the designer a nearly empty set of
keys to fill, under the same fingers as the letters. The layer article
[explains how layers work](article:what-are-keyboard-layers); here we look at
how three designers filled one.

## Arensito: a code corpus and the « what comes next » rule

Håkon Hallingstad started Arensito in autumn 2000, while writing LaTeX. He
found QWERTY "incredible difficult" for special characters such as `\`, `^`
and `_`, and set out to fix it. His layout has three mostly independent parts:
a letter layer, an AltGr "programming characters" layer and a special-keys
layer.

For the symbol layer, he built a separate corpus. He collected files in
C/C++, Java, LaTeX, Matlab, Perl, Python and XML, a Linux user manual and a
large file of numbers. He extracted the special characters from each and
averaged their frequencies. That is the first lesson: the symbol layer was
measured on the texts where symbols matter.

The second lesson is a placement rule based on what comes next. Enter sits on
his right hand. Characters that are often followed by Enter, especially `{`,
`}`, `;` and `:`, therefore went on the left hand, so that the two presses
alternate hands. His AltGr layer, as published on his main page, reads:

```text
{ } [ ]       _ < > $
; / - 0 :   \ 1 ( ) =
6 7 8 9 +   * 2 3 4 5
```

The page says this "places the most used characters in programs under your
fingertips, and manages to keep the layout easy to remember". Note `(` and `)`
side by side on the right home row, and most digits on the layer's bottom row.

## AFNOR: letters fixed, symbols optimised

The French standard NF Z71-300, published by AFNOR in April 2019, took the
opposite route for its improved AZERTY ([the full story](post:the-afnor-2019-azerty-standard)).
Its press kit says that the 26 letters and the digits do not move from their
usual AZERTY places, and that 93 % of the known positions stay unchanged.
Only the other characters were placed anew.

How were they placed? According to the press kit, researchers in
human-computer interaction from Aalto University, helped by Inria, the Max
Planck Institute for Informatics and ETH Zurich, built a system to evaluate
and design layouts under constraints set, and often adjusted, by the
standards committee. Machines computed the best positions for the characters
to add, from very large French text corpora supplied notably by ELRA.

The lesson here is that a symbol layer can be optimised even when the
letters are frozen. The letters become fixed slots, and the problem shrinks
to placing a few dozen characters around them. The cost is that the letters
keep their old weaknesses: an [AFNOR AZERTY](term:afnor-azerty) still has
AZERTY's letter arrangement.

## Ergopti: all symbols on AltGr, close to home

[Ergopti](page:ergopti) puts all its symbols on the AltGr layer, on the three
letter rows, so brackets, quotes and maths signs sit under the fingers. To
make room, it dropped most of the rare characters and dead keys of BÉPO and
Optimot. Its digits stay on the base layer, without Shift. The details are in
[a post of their own](post:ergopti-altgr-symbols-and-direct-numbers).

The extended version, run by the [Ergoptia](page:ergoptia-features) app, goes
one step further for code. The Ergoptia site describes it as turning
"tedious code combinations" into inward rolls on Ergopti's home row. That is
the same move as Arensito's Enter rule: look at what comes before and after a
symbol, not only at how often it appears.

## How we measure a symbol layer

Ergopti's analyser ships three code corpora beside its prose corpora, each a
real open-source project under the MIT licence:

| Corpus id         | Language   | Source                             |
| ----------------- | ---------- | ---------------------------------- |
| `code_javascript` | JavaScript | lodash 4.17.21, `lodash.js`        |
| `code_python`     | Python     | rich 13.7.1, four modules          |
| `code_rust`       | Rust       | ripgrep 14.1.0, three source files |

The analyser types every character of a corpus through the layout, with its
modifiers. Two metrics speak directly to the symbol layer.
`modifier_usage` is the share of characters typed with Shift or AltGr held,
and `altgr_usage` the share typed with AltGr. Both count against a layout in
the global score, because a held modifier is an extra press.

On these corpora, Ergopti types {{data:analysis.ergopti.altgr_usage.code_javascript}} %
of the lodash characters with AltGr, {{data:analysis.ergopti.altgr_usage.code_python}} %
of the rich ones and {{data:analysis.ergopti.altgr_usage.code_rust}} % of the
ripgrep ones. On French Wikipedia the same share is
{{data:analysis.ergopti.altgr_usage.fr_wikipedia_1m}} %. You can compare other
layouts on the same code in the [Lab](page:lab-compare).

A share like this does not say whether a symbol is in a good place. For that,
the same pair metrics as for letters apply: a `(` typed by the same finger as
the letter before it is a same-finger pair like any other, and the analyser
counts it as one.

## What to take away

- A symbol layer needs its own corpus: prose and code do not use the same
  symbols.
- Arensito measured symbols on code and placed them by what follows them,
  such as Enter.
- AFNOR froze the letters and optimised only the other characters, under a
  committee's constraints.
- Ergopti groups its symbols on AltGr near the home row, and Ergoptia adds
  rolls for common code sequences.
- When you compare layouts for programming, measure them on code, and look at
  modifier use as well as same-finger pairs.

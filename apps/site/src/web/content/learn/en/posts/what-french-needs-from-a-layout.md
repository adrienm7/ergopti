---
type: post
slug: what-french-needs-from-a-layout
locale: en
title: What French needs that English keyboard layouts ignore
summary: 'French is not English with a few accents. It needs é, è, à, ç and œ, guillemets, a no-break space before ; : ? and !, and many apostrophes. English-tuned layouts and analyzers often drop these characters, which hides real costs. Here is what French asks of a layout, and how French layouts answer.'
description: The characters and typing habits French needs from a keyboard layout, how French layouts reach them, and why English-tuned analyzers miss them.
related_terms:
  - character-frequency
  - dead-key
  - guillemets
  - narrow-no-break-space
  - corpus
  - layout-analyzer
related:
  - article:how-to-type-french-on-a-keyboard
  - post:dead-keys-1dfh-and-direct-accents
  - post:the-afnor-2019-azerty-standard
  - post:corpora-decide-layouts
  - post:why-ergopti-puts-e-where-it-is
keywords:
  - french keyboard layout requirements
  - french accents keyboard layout
  - typing french guillemets no-break space
  - french letter frequency accents
  - keyboard layout analyzer french
pages:
  - ergopti
  - lab-compare
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'What French needs that English layouts ignore'
sources:
  - title: Fréquence des caractères (bépo wiki)
    url: https://bepo.fr/wiki/Fréquence_des_caractères
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Présentation (bépo wiki)
    url: https://bepo.fr/wiki/Pr%C3%A9sentation
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Dossier de presse « Clavier informatique » (2 April 2019)
    url: https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
    publisher: AFNOR
    accessed: 2026-12-22
  - title: Présentation (Ergo-L)
    url: https://ergol.org/presentation/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Optimot, caractères et touches mortes
    url: https://optimot.fr/touches-mortes.html
    publisher: Optimot
    accessed: 2026-12-22
  - title: Optimot ISO layout file (KLAnext format)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: xkeyboard-config symbols/fr (variants bepo_afnor and afnor)
    url: https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr
    publisher: freedesktop.org
    accessed: 2026-12-21
  - title: Ergo-L layout source (keymaps/fr/ergol.toml)
    url: https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/keymaps/fr/ergol.toml
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Ergopti layout source (ergopti.toml)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ponctuations avec espace insécable automatique (Ergopti presentation page source)
    url: https://github.com/adrienm7/ergopti/blob/30acefd8fc2f3f7e715001fbbc42da284f3fa21c/apps/site/src/web/routes/ergopti/presentation/espace_insecable_automatique.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Reflection on Semimak, 3 months later
    url: https://www.semilin.dev/blog/reflection-on-semimak
    publisher: semilin
    accessed: 2026-12-22
  - title: Non-breaking space (Wikipedia, secondary)
    url: https://en.wikipedia.org/wiki/Non-breaking_space
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: bépo layout source (bepo.toml)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/bepo/sources/bepo.toml
    publisher: Ergopti repository
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Most famous keyboard layouts were designed for English. French uses the same
26 letters, plus accented letters, ç and œ, its own quotation marks, a special
space before some punctuation, and a lot of apostrophes. A layout or an
analyzer built for English often leaves all of this out. This post lists what
French asks for and how French layouts answer it.

## Beyond a to z

Start with counts. In our French Wikipedia sample, é alone is
{{data:corpus.fr_wikipedia_1m.char_share.é}} of all characters. Then
come è ({{data:corpus.fr_wikipedia_1m.char_share.è}}), à
({{data:corpus.fr_wikipedia_1m.char_share.à}}), ê
({{data:corpus.fr_wikipedia_1m.char_share.ê}}), ç
({{data:corpus.fr_wikipedia_1m.char_share.ç}}) and œ
({{data:corpus.fr_wikipedia_1m.char_share.œ}}). The apostrophe is
{{data:corpus.fr_wikipedia_1m.char_share.'}} as the straight mark and
{{data:corpus.fr_wikipedia_1m.char_share.’}} as the curly one.

The bépo project published similar counts long ago. On the bépo wiki, the
Thomas Tempé corpus (1,616,343 characters) gives é 1.807%, more than many
letters of the alphabet
([Fréquence des caractères](https://bepo.fr/wiki/Fréquence_des_caractères)).
Different corpora give different shares, but the order is stable: é is a
common letter in French, not a rare symbol. See
[character frequency](term:character-frequency).

## French typography adds its own signs

AFNOR's 2019 press kit for the French keyboard standard lists what was hard
or impossible to type on keyboards sold in France
([AFNOR press kit](https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf)):

- **Accented capitals**, such as É and À, and the capital Ç: a sentence that
  starts with « Ça » should not be written « Ca ».
- **Œ and Æ**, in words as simple as « œuf » and « œuvre ».
- **French [guillemets](term:guillemets)** « », which French uses for quotes
  instead of English "double quotes".
- **The no-break space** before two-part punctuation (; : ! ?) and between
  thousands in numbers. It never breaks a line, so a `?` is never left alone
  at the start of the next line.
- **Ÿ**, rare but real, as in the town name L'Haÿ-les-Roses.

French typography uses a thinner version, the
[narrow no-break space](term:narrow-no-break-space), before ; ! and ?
([Wikipedia](https://en.wikipedia.org/wiki/Non-breaking_space)). Either way, it is a character English never needs.

## Apostrophes and contractions

French elides vowels all the time: l'ami, d'accord, qu'il, j'ai, c'est. That
makes the apostrophe a frequent key, and it creates letter pairs across the
apostrophe that an analyzer should see. Q is a special case too: in our French
sample, q is almost always followed by u. A French layout cannot treat `qu`
as a rare pair.

English has a mild version of this problem. The author of Semimak, an English
layout, reported three months after release that words like _you're_,
_you'll_ and _I'll_ gave bad [same-finger bigrams](term:same-finger-bigram)
on the left ring finger, and published a variant to fix them
([Reflection on Semimak](https://www.semilin.dev/blog/reflection-on-semimak)).
French elides all the time, so a French layout has every reason to check the
same kind of pair.

## How French layouts reach these characters

French layouts answer the same need in different ways. The table reads each
layout's own files; "direct" means one key press, no modifier.

| Layout       | é                  | ç                  | « »                         |
| ------------ | ------------------ | ------------------ | --------------------------- |
| BÉPO 1.1     | direct             | direct (own key)   | direct, number row          |
| Optimot      | direct             | direct (own key)   | direct, number row          |
| Ergo-L       | dead key ★, then s | dead key ★, then c | Shift + 2 and Shift + 3     |
| AZERTY AFNOR | direct, number row | AltGr + c          | direct, number row          |
| Ergopti      | direct             | AltGr + c          | AltGr, with no-break spaces |

Ergo-L's choice is deliberate. Its authors keep every letter within one key
of the home position, which they call 1DFH, and reach all French accents
through one [dead key](term:dead-key). They state the cost themselves: 2.5% to
4.0% more keystrokes for a French text
([Ergo-L presentation](https://ergol.org/presentation/)). The trade-offs of
each approach are the topic of
[Dead keys, 1DFH and direct accents](post:dead-keys-1dfh-and-direct-accents).

The space before punctuation gets two kinds of answers too. Ergo-L and the
AFNOR edition of BÉPO put the narrow no-break space on Shift+Space. BÉPO 1.1
puts the ordinary no-break space there, and the narrow one on
Shift+AltGr+Space. BÉPO's
presentation page also notes that ; : ! and ? are on Shift, so the typist stays on one level
([bépo wiki](https://bepo.fr/wiki/Pr%C3%A9sentation)). Ergopti's Shift layer
goes one step further: it types ; : ? and ! with a no-break space already in
front (the narrow one before ; ? and !, the layout source shows), while AltGr gives the bare sign for code and English
([Ergopti presentation page source](https://github.com/adrienm7/ergopti/blob/30acefd8fc2f3f7e715001fbbc42da284f3fa21c/apps/site/src/web/routes/ergopti/presentation/espace_insecable_automatique.svelte)).
The AFNOR AZERTY kept the 26 letters where they were and placed the special
characters with an optimizer; that story is in
[The AFNOR 2019 AZERTY standard](post:the-afnor-2019-azerty-standard).

::demo{name="dead-key-demo"}

## What an English-tuned analyzer does with French

A [layout analyzer](term:layout-analyzer) reads a text and counts how a layout
types it. Many popular analyzers describe only 30 keys: three rows of ten. A
layout file for such a tool has no room for é, è, à, ç, « or a no-break
space. So what happens to those characters?

It depends on the tool, and the answer changes the numbers. In cmini, a
popular English analyzer, characters missing from the layout file stay in the
total, so its French percentages, such as the SFB rate, come out low for
every layout. Our own analyzer
counts them apart, as an "unsupported" share, and measures every layer, dead
key and modifier press. Neither choice is wrong. But a French SFB rate from a
30-key tool and one from a full-layout tool are not the same measurement.
How we count is explained in [How we measure SFB](post:how-we-measure-sfb).

The corpus matters as much as the tool. An English corpus has almost no
accents, so a layout tuned on it has no reason to place é well. A French
corpus without apostrophes or guillemets hides their cost. More on this in
[Corpora decide layouts](post:corpora-decide-layouts).

## What it costs, measured

On our French Wikipedia sample, here is how often each layout needs a dead key
or a modifier:

| Layout       | Dead-key presses                                              | Shift or AltGr held                                           |
| ------------ | ------------------------------------------------------------- | ------------------------------------------------------------- |
| AZERTY       | {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}}       | {{data:analysis.azerty.modifier_usage.fr_wikipedia_1m}}       |
| AZERTY AFNOR | {{data:analysis.azerty_afnor.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.modifier_usage.fr_wikipedia_1m}} |
| BÉPO         | {{data:analysis.bepo.dead_key_usage.fr_wikipedia_1m}}         | {{data:analysis.bepo.modifier_usage.fr_wikipedia_1m}}         |
| Optimot      | {{data:analysis.optimot.dead_key_usage.fr_wikipedia_1m}}      | {{data:analysis.optimot.modifier_usage.fr_wikipedia_1m}}      |
| Ergo-L       | {{data:analysis.ergol.dead_key_usage.fr_wikipedia_1m}}        | {{data:analysis.ergol.modifier_usage.fr_wikipedia_1m}}        |
| Ergopti      | {{data:analysis.ergopti.dead_key_usage.fr_wikipedia_1m}}      | {{data:analysis.ergopti.modifier_usage.fr_wikipedia_1m}}      |

These are our analyzer's figures on our sample. Compare the same layouts on
your own text in [Compare layouts in Ergopti Lab](page:lab-compare).

## What to keep in mind

- French needs accented letters, ç, œ, guillemets, a no-break space and
  frequent apostrophes. None of them is rare.
- Each French layout reaches them its own way: direct keys (BÉPO, Optimot,
  Ergopti), one dead key (Ergo-L), or optimized special characters around the
  old letters (AZERTY AFNOR).
- An analyzer that only knows 30 keys cannot see these characters. Check what
  it does with them before you trust a French score.
- English has its own small version of the problem, in contractions like
  _you're_.
- For a hands-on guide to typing French on any keyboard, read
  [How to type French on a keyboard](article:how-to-type-french-on-a-keyboard).

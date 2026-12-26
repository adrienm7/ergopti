---
type: post
slug: the-afnor-2019-azerty-standard
locale: en
title: 'The AFNOR 2019 standard: how France optimized AZERTY'
summary: In 2019 France published its first keyboard standard, NF Z71-300. It defines an improved AZERTY that keeps the letters and digits in place but moves the special characters. An optimizer chose their places from billions of characters and timed key presses. It also standardizes BÉPO. Here is how it was built.
description: How the French NF Z71-300 keyboard standard was built in 2019, why its AZERTY kept the letters, and what changed for typists.
related_terms:
  - afnor-azerty
  - azerty
  - bepo
  - corpus
  - layout-optimizer
  - dead-key
related:
  - post:what-french-needs-from-a-layout
  - post:dead-keys-1dfh-and-direct-accents
  - post:corpora-decide-layouts
  - article:how-to-type-french-on-a-keyboard
  - article:what-is-keyboard-layout-optimization
keywords:
  - afnor azerty
  - nf z71-300 keyboard standard
  - new french azerty keyboard 2019
  - azerty amélioré
  - french keyboard standard bepo
pages:
  - lab-compare
  - lab-try
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'The AFNOR 2019 standard: how a ministry optimised AZERTY'
  - path: packages/layout/layouts/docs/research/azerty-afnor.md
    text: 'NF Z71-300 "Dispositions de clavier bureautique français"'
sources:
  - title: Dossier de presse « Clavier informatique » (2 April 2019)
    url: https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf
    publisher: AFNOR
    accessed: 2026-12-22
  - title: NF Z 71-300, draft for public enquiry (June 2017)
    url: https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf
    publisher: AFNOR (copy hosted by lafibre.info)
    accessed: 2026-12-22
  - title: Vers une norme française pour les claviers informatiques
    url: https://www.culture.gouv.fr/Thematiques/Langue-francaise-et-langues-de-France/Nos-missions/Innover-dans-le-domaine-des-langues-et-du-numerique/Les-technologies-de-la-langue-et-la-normalisation/Vers-une-norme-francaise-pour-les-claviers-informatiques
    publisher: Ministère de la Culture
    accessed: 2026-12-22
  - title: Claviers « azerty » amélioré et bépo, retour en détail sur la norme volontaire de l'AFNOR
    url: https://next.ink/article/67118/claviers-azerty-ameliore-et-bepo-retour-en-detail-sur-norme-volontaire-afnor
    publisher: Next
    accessed: 2026-12-22
  - title: Norme AZERTY
    url: https://norme-azerty.fr/
    publisher: norme-azerty.fr
    accessed: 2026-12-21
  - title: La norme française de dispositions de clavier a été publiée
    url: https://linuxfr.org/news/la-norme-francaise-de-dispositions-de-clavier-a-ete-publiee
    publisher: LinuxFr.org
    accessed: 2026-12-22
  - title: xkeyboard-config symbols/fr (variants afnor and basic)
    url: https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr
    publisher: freedesktop.org
    accessed: 2026-12-21
  - title: Historique (bépo wiki)
    url: https://bepo.fr/wiki/Historique
    publisher: bepo.fr
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

On 2 April 2019, AFNOR, the French standards body, published NF Z71-300, the
first French keyboard standard. It did something unusual. Instead of
replacing AZERTY, it kept every letter and digit where it was and used an
optimizer to place everything else. Beside it, the same standard took in
BÉPO for people ready to relearn. Here is how it was built.

## The problem it set out to fix

France had no keyboard standard, unlike many of its neighbors. Keys moved between
operating systems and brands, and some were missing. The Ministry of Culture wrote that
it was "almost impossible to write correct French" with a keyboard sold in France
([Ministère de la
Culture](https://www.culture.gouv.fr/Thematiques/Langue-francaise-et-langues-de-France/Nos-missions/Innover-dans-le-domaine-des-langues-et-du-numerique/Les-technologies-de-la-langue-et-la-normalisation/Vers-une-norme-francaise-pour-les-claviers-informatiques)).
The ministry turned to AFNOR in 2015, and its paper "Vers une norme française pour les
claviers informatiques" came out on 14 January 2016.

AFNOR's press kit lists the gaps: accented capitals such as É and Ç, the
ligatures æ and œ, French [guillemets](term:guillemets) « », the no-break
space before ; : ! ?, and characters needed by the regional languages of
France ([AFNOR press kit](https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf)).

## Who built it

The work happened in an AFNOR commission. According to the 2017 draft, it
included Ergodis (the association behind BÉPO), the keyboard maker Cherry,
Orange, Inria, universities and the Ministry of Culture
([NF Z71-300 draft](https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf)).
The draft went to public inquiry in June 2017. The press kit says it received
more than 3,000 comments, all reviewed by the commission before publication.

The commission faced two strong and opposite demands: change nothing, or
change everything. Its answer was two layouts with the same set of
characters, for different uses.

## How the AZERTY annex was optimized

The draft's annex on the "modernized AZERTY" explains the method. According to
the press kit, human-computer interaction researchers at Aalto University ran
the optimization, with help from researchers at Inria Lille, the Max Planck
Institute for Informatics and ETH Zurich.

1. **Fix the letters and digits.** The 26 letters and the digits 0–9 stayed in
   their AZERTY slots. Only special characters moved: scenarios with up to 122
   of them, against 46 in the old AZERTY, on up to 129 slots across the plain,
   Shift, AltGr and AltGr+Shift levels.
2. **Build a large [corpus](term:corpus).** More than five billion characters,
   from formal texts (French Wikipedia, law, news articles), popular texts
   (emails, tweets, Facebook posts) and program code.
3. **Time real key presses.** Participants typed 7,560 possible slot sequences,
   each one by at least three different people. More than 630 people took
   part through the CrowdFlower platform and about 270 as volunteers.
4. **Solve an integer program.** The problem was written as an integer
   linear program and solved with the commercial solver Gurobi. The
   committee then explored scenarios and weightings with it, and finally made
   manual adjustments on the best solution.

### Four criteria, one of them familiarity

The optimizer balanced four weighted criteria, in the draft's words:

- **Performance**: minimize the time to type frequent special characters
  before or after a fixed letter, such as é then e.
- **Associations**: similar characters sit close together, like ( and ).
- **Familiarity**: the most used special characters stay close to their place
  in the old AZERTY, "to make adaptation easier".
- **Ergonomics**: frequent pairs should be easy to type. The draft notes that
  repeating extreme movements can lead to musculoskeletal disorders, and that
  modifiers such as AltGr and Shift can encourage awkward wrist postures.

Familiarity as an explicit, weighted goal is the striking part. Most layout
optimizers score a layout as if nobody had ever typed before. This one gave a
price to habit.

## BÉPO, the other annex

Annex B of the standard is [BÉPO](term:bepo), in a version tuned for dead keys.
The press kit presents it for people who accept relearning for ergonomics.
Annex C compares the two plainly. The AZERTY keeps the letter layout of the
current AZERTY, "which has been associated with risks of musculoskeletal
disorders". BÉPO was designed to reduce those risks, but it asks for more
effort to adapt.

That is an honest trade-off written into a national standard. It is also a
claim the standard makes, not a medical finding of ours. If typing hurts, see
a health professional; the evidence is discussed in
[Typing ergonomics and RSI](article:typing-ergonomics-and-rsi).

## What changed for a typist

AFNOR says 93% of known key positions stay unchanged. Here is what moves,
read from the Linux implementation `fr(afnor)` against the classic `fr(basic)`
(the press kit notes that Windows offers no way to type an acute capital such
as É)
([xkeyboard-config](https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr)):

| What                   | Classic AZERTY              | AZERTY AFNOR                   |
| ---------------------- | --------------------------- | ------------------------------ |
| Number row, no Shift   | & é " ' ( - è \_ ç à ) =    | à é è ê ( ) ‘ ’ « » ' ^        |
| Digits                 | Shift + number row          | Shift + number row (unchanged) |
| Bottom-row punctuation | , ; : ! (period on Shift)   | . , : ; with no Shift          |
| ç and ù                | own keys                    | AltGr + c, AltGr + u           |
| É and other capitals   | no acute capital on Windows | AltGr + Shift on the same key  |
| @                      | AltGr + à                   | key left of 1                  |

The press coverage adds other details: nearly 60 new characters, AltGr
"modes" for currencies, Greek and other European characters, and the broken
bar ¦ replaced by | ([Next](https://next.ink/article/67118/claviers-azerty-ameliore-et-bepo-retour-en-detail-sur-norme-volontaire-afnor)).
You can try it in [Try a layout in Ergopti Lab](page:lab-try).

Because the letters did not move, the letter metrics of the two AZERTYs are
almost the same. On our French Wikipedia sample:

| Metric              | Classic AZERTY                                          | AZERTY AFNOR                                                  |
| ------------------- | ------------------------------------------------------- | ------------------------------------------------------------- |
| SFB                 | {{data:analysis.azerty.sfb.fr_wikipedia_1m}}            | {{data:analysis.azerty_afnor.sfb.fr_wikipedia_1m}}            |
| Dead-key presses    | {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.dead_key_usage.fr_wikipedia_1m}} |
| Shift or AltGr held | {{data:analysis.azerty.modifier_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.modifier_usage.fr_wikipedia_1m}} |
| Mark (QWERTY = 100) | {{data:analysis.azerty.mark.fr_wikipedia_1m}}           | {{data:analysis.azerty_afnor.mark.fr_wikipedia_1m}}           |

These are our analyzer's numbers on our sample, not AFNOR's. The standard's
sources publish no SFB or distance figure for the final layout. Compare more
layouts in [Compare layouts in Ergopti Lab](page:lab-compare).

## What critics said

The standard is voluntary, with no certification, and the manufacturer partner Cherry
only showed a prototype at launch (Next). The layout itself now comes with Linux and
with recent versions of Windows 11. On LinuxFr, commenters asked why it changed
characters instead of only adding new ones, as the Linux `fr-oss` variant does: breaking
compatibility, one wrote, has to be worth it. Others said `$` and some programming signs
are harder to reach, and that the plain backtick was replaced by a combining grave
accent
([LinuxFr](https://linuxfr.org/news/la-norme-francaise-de-dispositions-de-clavier-a-ete-publiee)).
These are users' opinions, but they show the price of familiarity: a small change still
breaks some habits, and the letters keep their old costs.

## What to keep in mind

- NF Z71-300 (2 April 2019) defines an improved AZERTY and BÉPO, with the same
  characters.
- The AZERTY kept its letters and digits; only special characters were
  optimized, with a five-billion-character corpus, timed key sequences and an
  integer program.
- Familiarity was one of four weighted criteria, beside speed, associations
  and ergonomics.
- The standard itself says the AZERTY letter layout is linked to
  musculoskeletal risks, and that BÉPO needs more effort to learn.
- For typing French today on any layout, read
  [How to type French on a keyboard](article:how-to-type-french-on-a-keyboard).

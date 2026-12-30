---
type: article
slug: how-to-avoid-same-finger-bigrams
locale: fr
translates: none
title: Qu’est-ce qu’un SFB, et comment en avoir peu sur un clavier ?
summary: 'Un SFB, ou bigramme de même doigt, est une suite de deux touches différentes tapées par un seul doigt, comme D puis E sur un clavier AZERTY. Le doigt doit relâcher, se déplacer, puis appuyer : rien ne se chevauche. Pour en avoir peu, les lettres qui se suivent souvent doivent aller à des doigts différents.'
description: Ce que sont les SFB, pourquoi ils ralentissent la frappe, les pires de l’AZERTY, et comment concevoir une disposition qui en a peu, mesures à l’appui.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson et Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Université Aalto
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - same-key-repeat
  - bigram
  - corpus
related:
  - article:what-is-keyboard-layout-optimization
  - article:column-composition
  - article:rolls-or-alternation
  - article:most-used-keys-on-a-keyboard
keywords:
  - bigramme de même doigt
  - SFB clavier
  - optimiser une disposition de clavier
pages:
  - lab-compare
  - lab-optimise
---

Le mot « de » est l’un des plus fréquents du français. Sur un clavier AZERTY, le D et le E
appartiennent au même doigt, le majeur gauche : il appuie sur D, relâche, monte d’une rangée, puis
appuie sur E. Cette suite s’appelle un [bigramme de même doigt](term:same-finger-bigram), ou SFB (de l’anglais _same-finger
bigram_). Les deux L de « elle » n’en forment pas un, car le doigt reste sur sa touche.

## Pourquoi les SFB ralentissent-ils la frappe ?

Avec deux doigts, le second se prépare pendant que le premier appuie. Avec un seul, tout attend. Une
étude de 2018, portant sur 136 millions de frappes, résume les travaux plus anciens, menés surtout auprès de dactylos de métier. Une paire tapée par deux mains y était plus rapide
d’environ 80 millisecondes qu’une paire tapée par un seul doigt.

Ce chiffre date de l’époque des machines à écrire. La même
étude montre que l’écart entre une main et deux mains s’est réduit depuis. Elle ne donne pas de nouvelle
mesure pour un doigt seul.

Fatiguent-ils aussi la main ? Ils ajoutent du mouvement, puisque le doigt voyage au lieu de se poser.
Aucune étude trouvée ne mesure la fatigue due à ces seules paires. Rien ne permet donc de promettre
moins de douleurs à qui en tape moins.

## Quels sont les pires SFB de l’AZERTY ?

Ceux du majeur gauche, qui porte à la fois le E, le D et le C.

::figure{name="same-finger" layout="azerty" corpus="fr_wikipedia_1m"}

La seule paire « de » représente {{data:same_finger.azerty.fr_wikipedia_1m.share_1}} des paires de
touches du texte. C’est plus que tous les SFB réunis d’Ergo-L, d’Ergopti ou d’Optimot. Au total,
l’AZERTY en compte {{data:analysis.azerty.sfb.fr_wikipedia_1m}}. Le mal n’est pas réparti sur tout
le clavier : il vient de quelques lettres très courantes qui partagent un doigt.

## Que donnent les autres dispositions en français ?

| Disposition | SFB                                           | Le plus fréquent                                                                                          |
| ----------- | --------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| AZERTY      | {{data:analysis.azerty.sfb.fr_wikipedia_1m}}  | {{data:same_finger.azerty.fr_wikipedia_1m.pair_1}}, {{data:same_finger.azerty.fr_wikipedia_1m.share_1}}   |
| Bépo        | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}    | {{data:same_finger.bepo.fr_wikipedia_1m.pair_1}}, {{data:same_finger.bepo.fr_wikipedia_1m.share_1}}       |
| Optimot     | {{data:analysis.optimot.sfb.fr_wikipedia_1m}} | {{data:same_finger.optimot.fr_wikipedia_1m.pair_1}}, {{data:same_finger.optimot.fr_wikipedia_1m.share_1}} |
| Ergopti     | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} | {{data:same_finger.ergopti.fr_wikipedia_1m.pair_1}}, {{data:same_finger.ergopti.fr_wikipedia_1m.share_1}} |
| Ergo-L      | {{data:analysis.ergol.sfb.fr_wikipedia_1m}}   | {{data:same_finger.ergol.fr_wikipedia_1m.pair_1}}, {{data:same_finger.ergol.fr_wikipedia_1m.share_1}}     |

Ces mesures portent sur un million de phrases de Wikipédia en français. Ergo-L arrive en tête, devant
Ergopti ; il passe en revanche plus souvent par une touche morte pour écrire les accents. Le « e. » du
bépo et d’Optimot est un E suivi d’un point : la ponctuation compte autant que les lettres.

## Que change l’échange de deux lettres seulement ?

Beaucoup. Les 325 façons d’échanger deux lettres de l’AZERTY ont été essayées. La meilleure consiste à
échanger le E et le L : ce seul geste ramène les SFB de
{{data:analysis.azerty.sfb.fr_wikipedia_1m}} à
{{data:exchange.el.azerty.fr_wikipedia_1m.sfb}}.

Le E quitte le D et le C, qu’il côtoie sans cesse, pour l’annulaire droit, où il ne trouve que le O et
la ponctuation. Le L, lui, côtoie bien moins souvent le D et le C. Le clavier obtenu n’a rien d’idéal,
mais il montre où se cache le gain : dans le choix des lettres qui partagent leur doigt avec le E.

## Comment concevoir une disposition qui en a peu ?

1. **Partir d’un texte vraiment tapé.** Les paires dépendent de la langue. Colemak, conçu pour
   l’anglais, passe de {{data:analysis.colemak.sfb.en_wikipedia_1m}} de SFB en anglais à
   {{data:analysis.colemak.sfb.fr_wikipedia_1m}} en français, où « eu » et « ue » abondent.
2. **Raisonner par doigt, et non par touche.** Le coût d’un doigt est la somme des paires que forment
   ses lettres. Mieux vaut choisir d’abord [les lettres de chaque doigt](article:column-composition), puis leur place exacte.
3. **Placer le E avant tout le reste.** Il rencontre presque toutes les lettres : ses voisines doivent
   être celles qu’il croise le moins.
4. **Surveiller les index.** Chacun couvre deux colonnes, donc six lettres et bien plus de paires.
5. **Compter le point, la virgule et l’apostrophe.** Un outil qui les ignore cache de vraies paires.
6. **Accepter la moins mauvaise paire.** Avec Ergopti, le C devait partager son doigt avec l’une de
   quatre consonnes très courantes. Le choix s’est porté sur le T, en connaissance de cause.

L’[Optimiser](page:lab-optimise) du Lab mène cette recherche tout seul, et le
[Comparer](page:lab-compare) montre les paires qui restent dans n’importe quelle disposition.

## Faut-il viser zéro ?

Non. Sous un ou deux pour cent, chaque nouveau gain se paie ailleurs : une lettre fréquente confiée à
un doigt faible, des écarts moins confortables ou des raccourcis déplacés. Le même doigt peut aussi
revenir une touche plus tard, comme le D et le S de « des » avec Ergopti : ce [second compte](article:same-finger-skipgrams-after-sfb) mérite autant d’attention que le premier.

Un peu de logique dans le clavier supprime une partie du reste. Ergopti+ ajoute par exemple une touche
de répétition et quelques règles après la virgule. Ces aides demandent un logiciel et de l’habitude, ce
qui ne convient pas à tout le monde.

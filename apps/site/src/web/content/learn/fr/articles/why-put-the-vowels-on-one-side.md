---
type: article
slug: why-put-the-vowels-on-one-side
locale: fr
translates: none
title: Pourquoi mettre les voyelles du même côté du clavier ?
summary: En français, trois paires de lettres sur quatre unissent une voyelle et une consonne. Avec les voyelles sous une main et les consonnes courantes sous l’autre, les mains se relaient presque sans arrêt. L’AZERTY fait l’inverse, si bien que « avec » ou « cette » s’écrivent de la seule main gauche.
description: Comment une disposition de clavier fait alterner les mains, pourquoi les voyelles en décident, et ce que l’on perd en échange, mesures à l’appui.
category: layouts
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson et Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Université Aalto
    accessed: 2026-12-24
  - title: Keyboard design in the electronic era, p. 6:6 (règles de placement des lettres)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hébergé par Maltron)
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - alternation
  - roll
  - same-hand-run
  - hand-balance
  - bigram
related:
  - article:rolls-or-alternation
  - article:how-to-avoid-same-finger-bigrams
  - article:column-composition
  - article:what-is-keyboard-layout-optimization
keywords:
  - alternance des mains clavier
  - voyelles du même côté du clavier
  - pourquoi les voyelles à gauche bépo
  - créer une disposition de clavier
pages:
  - lab-compare
  - lab-optimise
---

Sur un clavier AZERTY, le mot « avec » s’écrit de la seule main gauche : A, V, E et C sont tous de son
côté, et la main droite attend. Avec Ergopti, les mêmes lettres vont à gauche, à droite, à gauche, puis
à droite. Cette [alternance des mains](term:alternation) ne doit rien au hasard, et presque tout à la
place des voyelles.

## Pourquoi faire alterner les mains ?

Pendant qu’une main appuie, l’autre se place déjà sur la touche suivante. À l’époque des machines à
écrire, les paires tapées à deux mains étaient plus rapides de 30 à 60 millisecondes que celles d’une seule main. Une étude de 2018, sur 136 millions de frappes, trouve encore un avantage aujourd’hui, mais
de 5 à 20 millisecondes seulement. Chez les personnes qui tapent lentement, il s’inverse même.

Deux doigts d’une même main peuvent donc aller presque aussi vite, et le débat entre
[roulements et alternance](article:rolls-or-alternation) reste ouvert. Un point fait moins débat : mieux vaut éviter les longues suites d’une seule main. Lillian Malt, qui défendait pourtant les enchaînements d’une même main,
conseillait déjà de le faire en 1977.

## Quel rapport avec les voyelles ?

Une langue ne mélange pas ses lettres au hasard : une consonne appelle une voyelle, et inversement.
Sur un million de phrases de Wikipédia en français, {{data:letter_pairs.fr_wikipedia_1m.mixed}} des
paires de lettres différentes unissent une voyelle et une consonne. Il suffit donc de séparer ces deux
familles pour que les mains se relaient trois fois sur quatre.

L’AZERTY ne les sépare pas. Il coupe même les voyelles en deux groupes.

::figure{name="vowels" layout="azerty"}

Ergopti les réunit sous la main gauche, comme le bépo et Optimot avant elle.

::figure{name="vowels" layout="ergopti"}

## Que donnent les dispositions en français ?

| Disposition | Changements de main                                   | Mots écrits d’une seule main                    | Suites d’un même doigt                        |
| ----------- | ----------------------------------------------------- | ----------------------------------------------- | --------------------------------------------- |
| AZERTY      | {{data:analysis.azerty.hand_change.fr_wikipedia_1m}}  | {{data:one_hand.azerty.fr_wikipedia_1m.share}}  | {{data:analysis.azerty.sfb.fr_wikipedia_1m}}  |
| Ergo-L      | {{data:analysis.ergol.hand_change.fr_wikipedia_1m}}   | {{data:one_hand.ergol.fr_wikipedia_1m.share}}   | {{data:analysis.ergol.sfb.fr_wikipedia_1m}}   |
| Bépo        | {{data:analysis.bepo.hand_change.fr_wikipedia_1m}}    | {{data:one_hand.bepo.fr_wikipedia_1m.share}}    | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}    |
| Optimot     | {{data:analysis.optimot.hand_change.fr_wikipedia_1m}} | {{data:one_hand.optimot.fr_wikipedia_1m.share}} | {{data:analysis.optimot.sfb.fr_wikipedia_1m}} |
| Ergopti     | {{data:analysis.ergopti.hand_change.fr_wikipedia_1m}} | {{data:one_hand.ergopti.fr_wikipedia_1m.share}} | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} |

La troisième colonne porte sur les mille mots les plus courants, à partir de quatre lettres. Avec
l’AZERTY, elle compte « {{data:one_hand.azerty.fr_wikipedia_1m.word_1}} »,
« {{data:one_hand.azerty.fr_wikipedia_1m.word_2}} »,
« {{data:one_hand.azerty.fr_wikipedia_1m.word_3}} » ou
« {{data:one_hand.azerty.fr_wikipedia_1m.word_4}} ». Avec Ergopti, il n’en reste qu’un seul,
« {{data:one_hand.ergopti.fr_wikipedia_1m.word_1}} ».

Ergo-L garde des voyelles de chaque côté. Il alterne moins, tape davantage de
[roulements](term:roll), et obtient les meilleurs chiffres du tableau pour les
[suites d’un même doigt](article:how-to-avoid-same-finger-bigrams), ou [bigrammes de même doigt](term:same-finger-bigram). C’est un autre
compromis, et il se défend.

## Peut-on corriger l’AZERTY en déplaçant une seule voyelle ?

En partie. Parmi les 325 façons d’échanger deux lettres de l’AZERTY, celle qui fait le plus alterner les
mains échange le O et le R. Les changements de main passent alors de
{{data:analysis.azerty.hand_change.fr_wikipedia_1m}} à
{{data:exchange.or.azerty.fr_wikipedia_1m.hand_change}}, car le O rejoint le A et le E à gauche.

Échanger le E et le L fait un peu moins bien, avec
{{data:exchange.el.azerty.fr_wikipedia_1m.hand_change}}. Ce second échange divise pourtant presque par
deux les suites d’un même doigt, de {{data:analysis.azerty.sfb.fr_wikipedia_1m}} à
{{data:exchange.el.azerty.fr_wikipedia_1m.sfb}}, alors que le premier les laisse à
{{data:exchange.or.azerty.fr_wikipedia_1m.sfb}}. Une disposition réglée sur l’alternance seule passerait
à côté du meilleur échange.

## Que perd-on quand les voyelles sont réunies ?

- **Les consonnes qui se suivent restent d’un seul côté.** Elles forment
  {{data:letter_pairs.fr_wikipedia_1m.consonants}} des paires, comme NT, ST ou TR. Il faut alors les
  poser sur des doigts différents, de préférence voisins, pour en faire des roulements.
- **Les voyelles qui se suivent aussi restent d’un seul côté.** Avec {{data:letter_pairs.fr_wikipedia_1m.vowels}} des paires,
  « ou », « ai » ou « ie » pèsent lourd en français. En placer deux sous le même doigt se paie tout de suite.
- **Les roulements se font plus rares**, puisqu’ils demandent deux touches d’une même main.
- **Des voyelles voisines peuvent se confondre plus facilement.** Lillian Malt citait un décompte où
  près de la moitié des fautes portaient sur elles, et conseillait de les séparer. L’AZERTY les
  rapproche d’ailleurs aussi, avec U, I et O.
- **Les deux mains peuvent travailler inégalement.** Cela dépend des consonnes placées du côté des
  voyelles : l’[écart entre les mains](term:hand-balance) est de
  {{data:analysis.bepo.hand_imbalance.fr_wikipedia_1m}} avec le bépo, et de
  {{data:analysis.ergopti.hand_imbalance.fr_wikipedia_1m}} avec Ergopti.

## Comment s’y prendre pour sa propre disposition ?

1. **Choisir la main des voyelles.** À gauche, elles prennent la place des raccourcis Ctrl + C et
   Ctrl + V, et il faut [choisir entre les deux](article:keeping-shortcuts-on-the-left).
2. **Répartir A, E, I, O et U sur au moins quatre doigts**, en évitant de réunir deux voyelles qui se
   suivent souvent.
3. **Placer en face les consonnes les plus fréquentes** : S, N, T, R et L.
4. **Compléter la main des voyelles avec des consonnes rares**, sans oublier les accents, que le français
   demande partout.
5. **Vérifier les autres mesures** avant de s’arrêter, dans le [Comparer](page:lab-compare) du Lab.

L’[Optimiser](page:lab-optimise) peut aussi faire cette recherche tout seul, en tenant compte de toutes
les mesures à la fois.

## Faut-il viser l’alternance parfaite ?

Non, et la langue l’interdit de toute façon : un quart des paires réunit deux voyelles ou deux consonnes. Les trois dispositions du tableau qui réunissent leurs voyelles tournent autour de 70 % de
changements de main. Ce qui les départage, c’est ce qu’elles font des paires restantes.

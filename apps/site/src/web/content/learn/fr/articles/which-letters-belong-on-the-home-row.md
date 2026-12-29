---
type: article
slug: which-letters-belong-on-the-home-row
locale: fr
translates: none
title: Quelles lettres placer sous les doigts au repos ?
summary: Pour écrire en français, les concepteurs de dispositions sont presque tous d’accord sur huit lettres, qui sont A, E, I, N, R, S, T et U. Le L est pourtant plus fréquent que le U, et reste presque toujours dehors. En anglais, sept lettres font presque l’unanimité, et la huitième place se dispute entre le H et le O.
description: Les lettres que les dispositions de clavier placent sur la rangée de repos, comptées dans plusieurs centaines d’entre elles, et ce qui explique les absentes.
category: layouts
sources:
  - title: Bibliothèque de dispositions de l’analyseur
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/layout_library.json
    publisher: Dépôt d’Ergopti
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - home-row
  - home-row-usage
  - character-frequency
  - bigram
related:
  - article:most-used-keys-on-a-keyboard
  - article:why-put-the-vowels-on-one-side
  - article:how-to-avoid-same-finger-bigrams
  - article:why-ergopti-puts-e-where-it-is
keywords:
  - rangée de repos clavier
  - lettres les plus fréquentes clavier
  - créer sa disposition de clavier
  - disposition de clavier optimisée français
pages:
  - lab-compare
  - lab-optimise
---

Huit doigts au repos, donc huit places de choix : une lettre posée là se tape sans bouger. Qui les mérite ?
Plutôt que de donner un avis de plus, nous avons compté ce qu’ont choisi les autres. L’analyseur connaît
{{data:letters.fr.count}} dispositions différentes pour le français, et {{data:letters.en.count}} pour l’anglais.

## Quelles lettres font l’unanimité en français ?

::figure{name="letters" layouts="fr"}

La coupure est nette. Huit lettres sont presque partout, et la neuvième n’apparaît que dans une disposition sur
sept environ. L’AZERTY, lui, n’en place qu’une sous un doigt au repos : le S.

Une réserve s’impose : beaucoup de ces dispositions descendent les unes des autres. Un tel accord vient donc en partie de
l’héritage, et pas seulement de calculs refaits à chaque fois.

## Est-ce la liste des lettres les plus fréquentes ?

Presque, et l’exception est instructive. Les lettres les plus courantes de Wikipédia en français sont, dans
l’ordre, {{data:examples.top_letters.fr_wikipedia_1m}}. Le L arrive avant le U dans les textes, mais seules
{{data:letters.fr.l.resting}} des dispositions lui donnent une place au repos.

L’explication la plus simple tient aux [voyelles réunies d’un même
côté](article:why-put-the-vowels-on-one-side). A, E, I et U remplissent alors les quatre touches d’une main, et il
reste quatre places pour les consonnes. S, N, T et R passent devant le L.

## Et sous quel doigt ?

L’accord est moins fort, sauf pour deux lettres. Le E va au majeur dans
{{data:letters.fr.e.finger_share}} des dispositions, et le A à l’auriculaire dans {{data:letters.fr.a.finger_share}} d’entre elles. Le T revient
souvent à l’index, avec {{data:letters.fr.t.finger_share}} des dispositions.

Pour le N, le R ou le S, tout dépend des voisins. Chaque lettre partage son doigt avec celles des autres rangées,
et c’est de là que viennent les [suites d’un même doigt](article:how-to-avoid-same-finger-bigrams).

## Que choisissent les dispositions pour l’anglais ?

::figure{name="letters" layouts="en"}

Sept lettres font presque l’unanimité, et le U n’en fait pas partie. Pour la huitième place, le H et le O se
disputent l’essentiel des voix. Le O est l’une des lettres les plus fréquentes de l’anglais, mais le H suit sans cesse le
T.

## Que retenir pour sa propre disposition ?

1. **Partir de ces huit lettres** fait gagner du temps : pour le français, il reste peu à inventer de ce côté.
2. **Ne pas se fier à la seule fréquence.** Une lettre vaut aussi par celles qu’elle rencontre.
3. **Garder son énergie pour les autres rangées**, où les concepteurs ne sont presque jamais d’accord.

L’[Optimiser](page:lab-optimise) part d’une disposition et cherche à l’améliorer, et le [Comparer](page:lab-compare) dit ce que
vaut le résultat.

---
type: article
slug: why-are-keyboards-not-in-alphabetical-order
locale: fr
translates: none
title: Pourquoi le clavier n’est-il pas dans l’ordre alphabétique ?
summary: 'L’idée a été essayée, y compris en France : les 110 000 premiers Minitel de Telic Alcatel avaient un clavier ABCD. Les débutants n’y gagnaient rien, et les habitués de l’AZERTY y perdaient. Dans notre propre essai, un clavier alphabétique fait taper bien plus de paires de touches par un même doigt que l’AZERTY.'
description: Ce qu’a donné le clavier alphabétique du Minitel, ce qu’en dit une étude de 1982, et ce que coûterait un clavier ABCDEF pour écrire en français.
category: layouts
sources:
  - title: Telic ABCD
    url: https://minitel.us/terminals/telic-abcd
    publisher: Minitel Research Lab
    accessed: 2026-12-24
  - title: Why Alphabetic Keyboards Are Not Easy to Use (Norman and Fisher, Human Factors, 1982)
    url: https://doi.org/10.1177/001872088202400502
    publisher: Human Factors
    accessed: 2026-12-24
  - title: Minitel, note de lecture
    url: https://www.bortzmeyer.org/minitel.html
    publisher: Stéphane Bortzmeyer
    accessed: 2026-12-24
  - title: On the Prehistory of QWERTY
    url: https://repository.kulib.kyoto-u.ac.jp/server/api/core/bitstreams/dc434be9-80cd-499b-a984-f9fa35954c3b/content
    publisher: Université de Kyoto
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - azerty
  - same-finger-bigram
  - home-row-usage
  - touch-typing
related:
  - article:why-is-the-keyboard-qwerty
  - article:how-to-avoid-same-finger-bigrams
  - article:which-letters-belong-on-the-home-row
  - article:how-to-choose-a-keyboard-layout
keywords:
  - pourquoi le clavier n’est pas dans l’ordre alphabétique
  - clavier alphabétique
  - clavier abcdef
  - minitel clavier abcd
pages:
  - lab-compare
---

Tout le monde connaît l’alphabet. Un clavier qui le suivrait devrait donc s’utiliser sans rien apprendre. La France
a fait l’essai grandeur nature, avec le Minitel.

## Que s’est-il passé avec le Minitel ?

Au début des années 1980, l’administration des télécommunications installe des terminaux dans les foyers. Peu de
gens ont alors touché un ordinateur, et un clavier alphabétique paraît plus simple. Les 110 000 premiers appareils
de Telic Alcatel, l’un des fabricants, sortent donc avec des touches rangées de A à Z.

D’après le Minitel Research Lab, ceux qui n’avaient jamais tapé s’en sortaient aussi bien qu’avec un AZERTY, mais pas
mieux. Les habitués de l’AZERTY, eux, étaient gênés. Les séries suivantes sont revenues à l’AZERTY.

L’idée n’était pas neuve : la première machine de Christopher Latham Sholes, en 1868, avait déjà ses touches dans
l’ordre alphabétique. Les lettres ont ensuite bougé pendant des années, jusqu’au
[QWERTY](article:why-is-the-keyboard-qwerty) dont l’AZERTY est un cousin.

## Pourquoi les débutants n’y gagnent-ils rien ?

Donald Norman et Diane Fisher ont étudié la question en 1982. Dans leurs essais, les claviers alphabétiques font
moins bien que le QWERTY, et même moins bien que des lettres placées au hasard.

Connaître l’alphabet ne dit pas où se trouve une lettre. Pour atteindre le P, il faut calculer de combien il suit le
M, puis deviner sur quelle rangée il tombe. Chercher la touche des yeux va aussi vite.

## Et une fois le clavier connu ?

C’est ce que nous avons pu mesurer. Nous avons remis dans l’ordre les 26 lettres d’un AZERTY, sans toucher aux
accents ni à la ponctuation.

::figure{name="alphabet" layout="azerty"}

Voici ce que donnent les deux claviers pour écrire un million de phrases de Wikipédia en français.

| Mesure                                     | Alphabétique                                  | AZERTY                                               |
| ------------------------------------------ | --------------------------------------------- | ---------------------------------------------------- |
| Paires de touches tapées par un même doigt | {{data:alphabet.fr_wikipedia_1m.sfb}}         | {{data:analysis.azerty.sfb.fr_wikipedia_1m}}         |
| Frappes sur la rangée de repos             | {{data:alphabet.fr_wikipedia_1m.home_row}}    | {{data:analysis.azerty.home_row.fr_wikipedia_1m}}    |
| Paires de touches qui changent de main     | {{data:alphabet.fr_wikipedia_1m.hand_change}} | {{data:analysis.azerty.hand_change.fr_wikipedia_1m}} |

La première ligne condamne l’idée. Les [suites d’un même doigt](article:how-to-avoid-same-finger-bigrams), ou
[bigrammes de même doigt](term:same-finger-bigram), sont les paires les plus lentes pour qui tape vite, et l’alphabet les multiplie. Il place le E, le D, le N et le O sous le même
doigt, alors que « {{data:alphabet_pairs.fr_wikipedia_1m.pair_1}} »,
« {{data:alphabet_pairs.fr_wikipedia_1m.pair_2}} » et « {{data:alphabet_pairs.fr_wikipedia_1m.pair_3}} » sont partout
en français.

La deuxième ligne est plus inattendue : l’ordre alphabétique sert mieux la rangée de repos que l’AZERTY. Le L, le N, le
R, le S et le T y tombent par chance.

## L’AZERTY est-il donc un bon ordre ?

Il est surtout celui que tout le monde connaît. Aucun des deux n’a été pensé pour écrire avec dix doigts. Des
dispositions plus récentes font nettement mieux sur ces mesures : avec Ergopti, un même doigt tape
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}} des paires, et la rangée de repos reçoit
{{data:analysis.ergopti.home_row.fr_wikipedia_1m}} des frappes.

Pour qui ne connaît encore aucun clavier, l’AZERTY reste le choix pratique en France, puisqu’il est partout. Pour
aller plus loin, mieux vaut [une disposition faite pour le français](article:how-to-choose-a-keyboard-layout) qu’une
disposition faite pour réciter l’alphabet. Le [Comparer](page:lab-compare) met deux dispositions côte à côte.

---
type: term
slug: finger-load
locale: fr
translates: 'fde8f266d491'
title: Charge des doigts
term: Charge des doigts
aliases: [répartition des frappes par doigt, utilisation des doigts, finger load, finger usage]
summary: La charge des doigts est la part de toutes les frappes que tape chaque doigt, pour une disposition et un texte donnés.
description: Ce que signifie la charge des doigts dans l’analyse d’une disposition, comment on la représente et comment Ergopti la mesure.
---

Les doigts n’ont pas tous la même force ni la même agilité. Une disposition qui
envoie beaucoup de lettres fréquentes aux auriculaires leur en demande plus
qu’une autre qui privilégie les index et les majeurs. La charge des doigts
montre cette répartition, souvent sous la forme d’un diagramme en barres ou
d’une carte de chaleur des touches.

Presque tous les outils partagent l’idée, mais pas l’objectif. Carpalx cite,
parmi les qualités d’une bonne disposition, « un usage limité des doigts
faibles, comme l’auriculaire et l’annulaire »{en: limited use of weak fingers,
like pinky and ring finger}. La mesure <span lang="en">finger balance</span> du
Keyboard Layout Optimizer vérifie que chaque doigt a une charge qui lui
convient, plus faible pour les auriculaires que pour les index. Oxeylyzer fixe
un plafond souple à l’utilisation d’un doigt. L’analyseur d’Ergo-L demande une
charge « bien répartie », qui épargne les auriculaires.

La charge dépend du [corpus](term:corpus) : la même disposition ne donne pas les
mêmes parts sur un texte anglais et sur un texte français.

L’analyseur d’Ergopti donne la part de chaque doigt dans tous les appuis, pouces
et modificateurs maintenus compris, ainsi que sa part dans les appuis hors
pouces. C’est cette seconde part qui est comparée à une charge idéale pour
calculer le [déséquilibre des doigts](term:finger-imbalance). La
[charge des auriculaires](term:pinky-load) et
l’[équilibre des mains](term:hand-balance) ont aussi leur page.

::demo{name="finger-load-heatmap"}

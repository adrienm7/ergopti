---
type: term
slug: hand-balance
locale: fr
translates: '1a621b47ec43'
title: Équilibre des mains
term: Équilibre des mains
aliases: [équilibre main gauche main droite, déséquilibre des mains, hand balance, hand imbalance]
summary: L’équilibre des mains est la répartition des frappes entre la main gauche et la main droite, pour une disposition et un texte donnés.
description: Ce que signifie l’équilibre des mains dans l’analyse d’une disposition, pourquoi il fait débat et comment Ergopti le mesure.
---

Si une main tape beaucoup plus que l’autre, elle fait plus de travail. En
QWERTY, beaucoup de lettres fréquentes de l’anglais, comme E, A, S, T et R, sont
à gauche.

Faut-il pour autant viser l’équilibre parfait ? La question fait débat. Carpalx
compte « l’équilibre des mains ou la priorité à la main droite »{en: balanced
hand-use vs right-hand priority} parmi les points ouverts d’un modèle de frappe.
Le Keyboard Layout Optimizer a une mesure, <span lang="en">hand
disbalance</span>, qui vérifie que la main gauche et la main droite ont une
charge comparable.

L’équilibre n’est pas l’[alternance](term:alternation). Une disposition peut
partager les appuis à 50/50 et obliger malgré tout à taper de longues
[suites d’une même main](term:same-hand-run).

Dans l’analyseur d’Ergopti, `hand_imbalance` est l’écart, en points de
pourcentage, entre les parts de la main gauche et de la main droite dans les
appuis hors pouces. Plus il est bas, mieux c’est. Les pouces sont laissés de
côté, car la barre d’espace écraserait tout le reste.

::demo{name="finger-load-heatmap"}

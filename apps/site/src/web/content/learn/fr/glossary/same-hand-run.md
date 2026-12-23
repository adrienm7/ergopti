---
type: term
slug: same-hand-run
locale: fr
translates: '435603c9fcd6'
title: Suite d’une même main
term: Suite d’une même main
aliases: [suite de frappes d’une main, enchaînement d’une main, same-hand run, hand run]
summary: Une suite d’une même main est une série de frappes consécutives faites par une main avant que l’autre ne prenne le relais.
description: Ce qu’est une suite d’une même main, pourquoi les longues séries d’une seule main comptent, et comment Ergopti les mesure.
---

Les suites courtes, de deux ou trois touches, sont la matière des
[roulements](term:roll). Les longues laissent une main faire tout le travail pendant
que l’autre attend. En QWERTY, « verre » et « traverse » se tapent entièrement de la
main gauche, et « minimum », de la main droite.

Le Keyboard Layouts Doc décrit le compromis. Les dispositions riches en roulements ont
des « hauts plus hauts »{en: higher highs}. Elles ont aussi des « bas plus bas »{en: lower lows}, avec de longues suites d’une même main. L’[alternance des mains](term:alternation),
elle, donne un rythme plus régulier. Le Keyboard
Layout Optimizer a des mesures voisines, comme la fréquence à laquelle aucun
changement de main n’a lieu dans un [trigramme](term:trigram).

La plupart des analyseurs ne regardent que les bigrammes et les trigrammes : ils ne
voient donc pas directement une suite de six touches. Dans Ergopti, la mesure
`hand_run` donne à chaque frappe un coefficient selon la longueur de la suite où elle
se trouve. Il vaut 1 pour une alternance parfaite, puis augmente avec la longueur. On
retire un à la moyenne de ces coefficients, puis on multiplie par 100 : le résultat est 0
quand les mains alternent à chaque touche. L’espace et les touches de pouce terminent une
suite. La longueur des suites est estimée à partir des bigrammes et des trigrammes de
touches, enchaînés les uns aux autres.

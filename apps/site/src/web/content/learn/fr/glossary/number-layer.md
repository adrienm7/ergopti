---
type: term
slug: number-layer
locale: fr
translates: '723feaa89f01'
title: Couche numérique
term: Couche numérique
aliases: [couche des chiffres, couche pavé numérique, number layer, num layer]
summary: Une couche numérique est une couche qui transforme un groupe de touches, souvent sous une seule main, en chiffres de 0 à 9 disposés comme un pavé numérique.
description: Ce qu’est une couche numérique, pourquoi les claviers compacts en ont une, et ce que l’on perd sans rangée des chiffres.
---

Beaucoup de [claviers compacts](term:compact-keyboard) n’ont pas de rangée des
chiffres et les placent sur une [couche](term:layer). Celle-ci peut par exemple
reproduire un pavé numérique sous la main droite. On trouve alors 7 8 9 sur la
rangée du haut, 4 5 6 sur la [rangée de repos](term:home-row), 1 2 3 en dessous, et
0 sous un pouce. Une autre peut garder les chiffres sur une seule rangée, dans l’ordre
habituel.

On accède en général à cette couche en maintenant une touche de pouce, par exemple
une touche [layer-tap](term:layer-tap), qui tape une touche normale sur un appui
bref. On peut aussi la verrouiller pour saisir beaucoup de chiffres, dans un
tableur par exemple. [QMK](term:qmk) a pour cela `MO` ou `LT` quand la couche est
maintenue et `TG` quand elle est verrouillée ; [ZMK](term:zmk) a `&mo`, `&lt` et
`&tog`.

Les chiffres se rapprochent ainsi de la rangée de repos, mais chaque nombre
demande désormais de maintenir une touche. On perd aussi l’habitude d’une rangée des
chiffres toujours au même endroit. Des dispositions comme
l’[AZERTY](term:azerty) français demandent déjà Maj pour les chiffres : c’est une
des raisons pour lesquelles certaines dispositions alternatives préfèrent les
donner en accès direct.

::demo{name="layer-switcher"}

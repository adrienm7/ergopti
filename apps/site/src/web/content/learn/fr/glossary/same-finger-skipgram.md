---
type: term
slug: same-finger-skipgram
locale: fr
translates: '9a0ca2513139'
title: Skipgramme de même doigt
term: Skipgramme de même doigt
aliases: [skipgrammes de même doigt, same-finger skipgram, SFS, DSFB]
summary: Un skipgramme de même doigt est une suite de trois touches dont la première et la troisième sont différentes et pressées par le même doigt.
description: Ce qu’est un skipgramme de même doigt (SFS), ce qui le distingue d’un SFB, et le poids que lui donnent les analyseurs.
---

Le skipgramme de même doigt (SFS) est un cousin moins gênant du
[bigramme de même doigt](term:same-finger-bigram) (SFB). Un autre doigt presse une
touche entre-temps, ce qui laisse au premier un peu de temps pour se déplacer. Mais
le trajet reste à faire et, à grande vitesse, ce temps est court.

Le Keyboard Layouts Doc prend l’exemple de `may` : en QWERTY, M et Y se tapent tous
deux avec l’index droit, avec A entre les deux. Le glossaire d’Ergo-L donne `e a d`
et `b u t`, en AZERTY comme en QWERTY. Quand la première et la troisième touche sont
la même (`e r e`), le doigt ne bouge pas : ce glossaire parle alors de skipgramme de
même touche (SKS).

Chaque outil a sa façon de peser les skipgrammes. Oxeylyzer appelle ceux-ci des dSFB
et en compte aussi des versions plus faibles, avec jusqu’à trois touches entre les
deux. Dans sa mesure de vitesse des doigts, genkey divise la distance par la
longueur de l’écart.

Dans l’analyseur d’Ergopti, `sfs` est la part des [trigrammes](term:trigram) de
touches sans l’espace dont la première et la troisième touche sont différentes et
tapées par un même doigt. La moitié de leur trajet compte aussi dans le
[trajet d’un même doigt](term:same-finger-travel).

::demo{name="sfs-highlighter"}

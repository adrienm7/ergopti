---
type: term
slug: base-layer
locale: fr
translates: 'c8de7e0dd8d2'
title: Couche de base
term: Couche de base
aliases: [couche par défaut, couche 0, couche principale, base layer, default layer]
summary: La couche de base est celle qu’un clavier utilise quand aucune autre couche n’est active, en général celle qui tape les lettres de la disposition.
description: Ce qu’est la couche de base d’un clavier, pourquoi l’essentiel de la frappe s’y passe et comment un micrologiciel permet d’en changer.
---

La couche de base est le point de départ, et celui où l’on revient toujours. Les
autres [couches](term:layer) se posent par-dessus, et relâcher la touche qui les
active ramène le clavier à la couche de base.

QMK l’appelle la « couche par défaut » : sa documentation la décrit comme une
couche de base toujours active, sur laquelle les autres s’empilent. Avec
`DF(layer)`, elle change jusqu’à ce que le clavier ne soit plus alimenté. Avec
`PDF(layer)`, elle change pour de bon, par exemple pour passer du
[QWERTY](term:qwerty) au [Dvorak](term:dvorak). Dans ZMK, les couches sont
numérotées à partir de 0, dans l’ordre du fichier de configuration. L’action
`&to` en active une et désactive toutes les autres, sauf celle par défaut.

Comme l’essentiel de la frappe se passe sur la couche de base, elle porte les
lettres et la ponctuation la plus courante de la
[disposition](term:keyboard-layout). Les analyseurs de dispositions notent
surtout ce qui s’y passe, et comptent Maj et les autres niveaux comme des appuis
en plus.

Sans micrologiciel personnalisé, la couche de base est tout simplement le niveau
1 de la disposition, c’est-à-dire les caractères obtenus sans maintenir de
[touche de modification](term:modifier-key).

::demo{name="layer-switcher"}

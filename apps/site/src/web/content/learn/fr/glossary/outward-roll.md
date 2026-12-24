---
type: term
slug: outward-roll
locale: fr
translates: 'a1d8f1f3eb02'
title: Roulement vers l’extérieur
term: Roulement vers l’extérieur
aliases: [roulement extérieur, outward roll, outroll, out-roll]
summary: Un roulement vers l’extérieur est un roulement dont les touches vont de l’index vers l’auriculaire d’une même main.
description: Ce qu’est un roulement vers l’extérieur, avec des exemples en QWERTY, et ce qui le sépare du roulement vers l’intérieur.
---

« Vers l’extérieur » veut dire vers l’auriculaire, c’est-à-dire vers le bord du
clavier. En QWERTY, `fd` (l’index, puis le majeur) et `ds` sont des roulements vers
l’extérieur de la main gauche ; `jk` et `kl`, de la main droite.

Ce sont bien des roulements : deux doigts différents d’une même main vont dans une
seule direction. Beaucoup de personnes les placent un peu en dessous des
[roulements vers l’intérieur](term:inward-roll), et le modèle d’effort de Carpalx
juge indésirable un roulement vers l’extérieur comme `ui`. Oxeylyzer, au contraire,
compte les deux directions parmi les mouvements les plus rapides. Mieux vaut donc
y voir une préférence.

Le glossaire d’Ergo-L définit le « roulement extérieur » comme au moins deux touches
d’une même main, de l’index vers l’auriculaire. Oxeylyzer et genkey le comptent sur
des [trigrammes](term:trigram) : deux touches d’une main et une de l’autre.

Dans l’analyseur d’Ergopti, `roll_out` est la part des [bigrammes](term:bigram) de
touches tapés d’une seule main, par deux doigts différents, en allant vers
l’auriculaire. Comme pour `roll_in`, plus la valeur est haute, mieux c’est, mais
chacune des deux mesures a son propre poids.

::demo{name="roll-visualiser"}

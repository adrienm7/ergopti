---
type: term
slug: inward-roll
locale: fr
translates: '50c20d15d55d'
title: Roulement vers l’intérieur
term: Roulement vers l’intérieur
aliases: [roulement intérieur, inward roll, inroll, in-roll]
summary: Un roulement vers l’intérieur est un roulement dont les touches vont des doigts extérieurs vers l’index de la même main.
description: Ce qu’est un roulement vers l’intérieur, avec des exemples en QWERTY, et comment Ergopti et d’autres outils définissent le sens.
---

« Vers l’intérieur » veut dire vers l’index, donc vers le centre du clavier. De
l’auriculaire à l’annulaire, de l’annulaire au majeur ou du majeur à l’index, le
mouvement va vers l’intérieur. En QWERTY, `df` (majeur puis index) et `sd` en
sont des exemples à gauche, `lk` et `kj` à droite.

Beaucoup d’analyseurs et de créateurs de dispositions préfèrent ce sens. D’après
le modèle d’effort de Carpalx, la plupart des gens trouvent `iu` (vers
l’intérieur) plus rapide et plus confortable que `it`. Les roulements vers
l’extérieur, comme `ui`, y sont jugés moins souhaitables. Pour le glossaire
d’Ergo-L, rouler vers l’intérieur est l’enchaînement le plus confortable qui
soit. C’est une préférence très répandue, et non une loi mesurée : le Keyboard
Layouts Doc dit seulement que certaines personnes tiennent compte du sens des
roulements.

Oxeylyzer et genkey comptent les roulements vers l’intérieur sur des
[trigrammes](term:trigram), c’est-à-dire trois touches de suite. Deux touches
d’une main vont vers l’index, et la troisième est tapée par l’autre main.

Dans l’analyseur d’Ergopti, chaque doigt a un rang, de l’auriculaire (0) à
l’index (3), et passer à un rang plus élevé, c’est aller vers l’intérieur. La
mesure `roll_in` porte sur les [bigrammes](term:bigram) de touches, les suites
de deux touches. Elle donne la part de ceux qui vont vers l’intérieur, tapés par
deux doigts différents d’une même main. Les touches de pouce ont le rang qui
suit celui de l’index.

::demo{name="roll-visualiser"}

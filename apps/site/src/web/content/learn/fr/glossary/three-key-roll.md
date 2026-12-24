---
type: term
slug: three-key-roll
locale: fr
translates: 'c337bf6fb4a1'
title: Roulement à trois touches
term: Roulement à trois touches
aliases: [roulement de trois doigts, three-key roll, 3roll, onehand, one-hand roll]
summary: Un roulement à trois touches est un trigramme tapé par trois doigts différents d’une même main, qui avancent dans la même direction du début à la fin.
description: Ce qu’est un roulement à trois touches (3roll ou onehand), avec des exemples en QWERTY, et comment les outils le comptent.
---

Un roulement à trois touches étend le [roulement](term:roll) à trois touches d’une même
main. Les doigts gardent la même direction d’un bout à l’autre, comme une vague. En
QWERTY, `wer` (annulaire, majeur, index) et `sdf` sont des roulements à trois touches de
la main gauche vers l’intérieur ; `fds` va vers l’extérieur.

Les noms varient. Le Keyboard Layouts Doc parle de « 3rolls » et signale qu’on les
appelle aussi « onehands ». genkey dit « onehand rolls » et Oxeylyzer « onehands » ; tous
deux les comptent comme souhaitables. Si la direction change au milieu, le trigramme est
une [redirection](term:redirect).

Le Doc note que les dispositions riches en roulements ont en général aussi plus de
redirections, et qu’aucune ne peut maximiser toutes les statistiques de
[trigrammes](term:trigram) à la fois.

Dans l’analyseur d’Ergopti, `roll3_in` compte les trigrammes d’une seule main, sans
doigt répété, dont les deux mouvements vont vers l’index. Pour `roll3_out`, les deux
mouvements vont vers l’auriculaire. Tous deux sont des parts des trigrammes de
touches sans l’espace, et plus la valeur est haute, mieux c’est.

::demo{name="roll-visualiser"}

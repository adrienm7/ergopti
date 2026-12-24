---
type: term
slug: row-jump
locale: fr
translates: '63750cfdcedd'
title: Saut de rangée
term: Saut de rangée
aliases: [changement de rangée, skipgram (au sens d’Ergopti), row jump, row skip]
summary: Un saut de rangée est une paire de touches consécutives tapées par deux doigts différents d’une même main, sur des rangées différentes.
description: Ce qu’est un saut de rangée, comment Ergopti le gradue selon les doigts et les rangées, et le sens que lui donne le Keyboard Layouts Doc.
---

Passer d’une rangée à l’autre avec une seule main demande un effort de plus, même
quand deux doigts se le partagent. Un saut de rangée n’est pas forcément un
[ciseau](term:scissor), car les doigts peuvent être dans l’ordre confortable.

En QWERTY, avec le doigté habituel, le `mi` de « minimum » est un saut de rangée de
la main droite. Le M est sur la rangée du bas, sous l’index, et le I sur la rangée du
haut, sous le majeur. Ce n’est pas un ciseau, puisque le doigt le plus haut est le
majeur, qui est aussi le plus long. Quant à `fe` (l’index sur la rangée de repos, le
majeur sur la rangée du haut), c’est un saut d’une seule rangée.

Le Keyboard Layouts Doc emploie l’expression « saut de rangée »{en: row skip or row jump}
dans un sens plus étroit. Un doigt atteint la rangée du haut pendant qu’un autre
doigt de la même main presse la rangée du bas. Il note qu’éviter tous ces mouvements
limite la conception d’une disposition, ce qui explique que les ciseaux soient
devenus la mesure la plus courante.

Dans l’analyseur d’Ergopti, `row_jump` suit la définition du mainteneur, qui
l’appelle « skipgram » dans ses notes : deux doigts différents d’une même main, sur
des rangées logiques différentes. Il est gradué selon deux axes, les doigts
(voisins, séparés par un doigt, ou index et auriculaire) et les rangées (une, ou
deux et plus). Quand c’est un seul doigt qui se déplace, il s’agit d’un
[bigramme de même doigt](term:same-finger-bigram) (SFB) : rien n’est donc compté
deux fois.

::demo{name="scissor-visualiser"}

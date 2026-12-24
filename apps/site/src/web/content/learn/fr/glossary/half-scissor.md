---
type: term
slug: half-scissor
locale: fr
translates: '708918ef9243'
title: Demi-ciseau
term: Demi-ciseau
aliases: [demi ciseau, bigramme en demi-ciseau, half scissor, HSB]
summary: Un demi-ciseau est un bigramme d’une seule main qui ressemble à un ciseau, mais dont les deux touches ne sont séparées que d’une rangée. C’est le cas, par exemple, quand le doigt le plus long presse la rangée de repos et le plus court celle du haut.
description: Ce qu’est un demi-ciseau, ce qui le distingue d’un ciseau complet et comment l’analyseur d’Ergopti le compte.
---

Dans un demi-ciseau, les doigts sont dans le même ordre malcommode que dans un
[ciseau](term:scissor) complet, mais l’écart vertical n’est que d’une rangée.
D’après le Keyboard Layouts Doc, il pose donc beaucoup moins de problèmes, sans
être idéal pour autant.

En QWERTY comme en AZERTY, avec le doigté classique, `dr` en est un exemple,
comme dans « drap ». Le D est sur la rangée de repos, sous le majeur, et le R
sur la rangée du haut, sous l’index. C’est donc le doigt le plus long qui se
trouve le plus bas.

D’après le Keyboard Layouts Doc, les touches d’un demi-ciseau (HSB) sont à une rangée d’écart. De plus, « le doigt qui préfère être plus haut ne l’est pas »{en: the
finger that prefers being higher is not}. Il décrit aussi des skipgrammes en
demi-ciseau, où un troisième doigt presse une touche entre les deux. Certains
comptent d’autres mouvements d’une rangée, comme l’auriculaire placé plus bas
que l’annulaire, un cas que le document aborde à propos des ciseaux complets.

Dans l’analyseur d’Ergopti, `half_scissors` compte les bigrammes d’une même main
tapés par deux doigts voisins, quand le plus long est exactement une rangée plus
bas que le plus court. Il a son propre poids, et chacun de ces bigrammes est
aussi un [saut de rangée](term:row-jump). Entre l’auriculaire et l’annulaire, un
demi-ciseau compte également comme
[bigramme auriculaire-annulaire](term:pinky-ring-bigram).

::demo{name="scissor-visualiser"}

---
type: term
slug: scissor
locale: fr
translates: '3f31d2ea34bd'
title: Ciseau
term: Ciseau
aliases: [bigramme en ciseau, ciseaux, scissor, full scissor, FSB]
summary: Un ciseau est un bigramme tapé par deux doigts d’une même main sur des touches séparées de deux rangées, dans une position malcommode. En général, le doigt le plus long doit descendre plus bas que le plus court.
description: Ce qu’est un ciseau dans l’analyse des dispositions de clavier, pourquoi les outils le définissent différemment, et comment Ergopti le compte.
---

Les doigts n’ont pas tous la même longueur : le majeur est le plus long,
l’auriculaire le plus court. Un ciseau les fait travailler à l’encontre de cette
forme, un peu comme deux lames qui se croisent.

En QWERTY ou en AZERTY, avec le doigté habituel, on en trouve un dans « écran » avec
`cr`. Le C est sur la rangée du bas, sous le majeur, et le R sur la rangée du haut,
sous l’index. Le doigt le plus long doit donc se replier pendant que le plus court
s’étire vers le haut.

Pour le Keyboard Layouts Doc, la définition est « intrinsèquement
subjective »{en: intrinsically subjective}, et les outils ne s’accordent pas :

- Le Keyboard Layouts Doc retient les touches séparées de deux rangées où « le doigt
  qui préfère être plus haut ne l’est pas »{en: the finger that prefers being higher is not}.
  Les doigts peuvent être voisins ou non.
- Oxeylyzer retient les touches voisines qui sautent deux rangées, comme `ex` et
  `u,`, avec quelques paires retirées ou ajoutées. Le `ex` du QWERTY y compte donc,
  alors que le doigt le plus haut est le majeur, qui est aussi le plus long.
- Le glossaire d’Ergo-L parle d’un bigramme qui demande un changement de rangée
  inconfortable.

Dans Ergopti, `scissors` compte les bigrammes tapés par deux doigts voisins d’une même
main, quand le plus long est au moins deux rangées plus bas que l’autre. Du plus long au plus court, l’ordre est majeur, annulaire, index, auriculaire. Sur une
seule rangée d’écart, c’est un [demi-ciseau](term:half-scissor). Tout ciseau est
aussi un [saut de rangée](term:row-jump).

D’autres outils comptent d’autres mouvements sous ce nom. L’article [Ciseaux : un mot,
quatre définitions](article:scissors-four-definitions) les met côte à côte.

::demo{name="scissor-visualiser"}

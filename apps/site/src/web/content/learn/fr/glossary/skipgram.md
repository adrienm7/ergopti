---
type: term
slug: skipgram
locale: fr
translates: 'f6fc28690f44'
title: Skipgramme
term: Skipgramme
aliases: [skip-gramme, skipgram, skip-gram, skip-1-gram]
summary: Un skipgramme est une paire de caractères ou de touches séparés par un ou plusieurs autres, comme la première et la troisième lettre d’un trigramme.
description: Ce qu’est un skipgramme dans l’analyse des dispositions, comment on compte les skip-1-grammes, et le sens particulier du mot chez Ergopti.
---

Dans « les », le l et le s forment un skip-1-gramme : une seule lettre, le e, les
sépare. Un skip-2-gramme a deux lettres au milieu, et ainsi de suite.

Les skipgrammes comptent parce qu’un doigt qui ressert peu après a peu de temps pour
se déplacer. Le Keyboard Layouts Doc en décrit deux aspects, la distance et le nombre
de touches intercalées. Dans le mot anglais <span lang="en">thought</span> tapé en
QWERTY, `t_g` est un skip-3-gramme de l’index gauche, à peine sensible, tandis que
`h_u` est un skip-1-gramme.

Les outils s’en servent de plusieurs façons. La vitesse des doigts de genkey divise
chaque distance par la longueur de l’écart, si bien qu’un écart plus grand compte
moins. Celle d’Oxeylyzer prend en compte les skipgrammes qui ont jusqu’à trois
caractères au milieu.

La mesure la plus courante est le
[skipgramme de même doigt](term:same-finger-skipgram). Certains outils comptent aussi
des skipgrammes en extension latérale ou en ciseau.

Attention aux noms : dans l’analyseur d’Ergopti, le mot « skipgram » du mainteneur
veut dire autre chose. C’est une paire de touches tapées par deux doigts différents
d’une même main sur des rangées différentes. Pour éviter la confusion, cette mesure
s’appelle ici [saut de rangée](term:row-jump).

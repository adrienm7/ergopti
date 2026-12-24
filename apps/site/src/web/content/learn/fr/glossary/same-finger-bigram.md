---
type: term
slug: same-finger-bigram
locale: fr
translates: 'd517c014815a'
title: Bigramme de même doigt
term: Bigramme de même doigt
aliases: [bigrammes de même doigt, same-finger bigram, SFB, SFU]
summary: Un bigramme de même doigt est une paire de touches consécutives et différentes que le même doigt doit presser l’une après l’autre.
description: Ce qu’est un bigramme de même doigt (SFB), pourquoi les dispositions de clavier cherchent à l’éviter, et comment Ergopti le compte.
---

Le doigt doit quitter une touche et se déplacer vers la suivante avant de pouvoir
appuyer à nouveau : les deux frappes ne peuvent donc pas se chevaucher. C’est ce qui
rend les bigrammes de même doigt lents et, à grande vitesse, souvent sources
d’erreurs. Pour la plupart des [analyseurs de dispositions](term:layout-analyzer),
c’est la première chose à réduire.

En voici deux exemples, avec le doigté habituel de la frappe à l’aveugle. En QWERTY
et en AZERTY, `ed` se tape deux fois avec le majeur gauche : E, puis D juste en
dessous. En QWERTY, `my` se tape avec l’index droit : M sur la rangée du bas, Y sur
la rangée du haut. Le Keyboard Layouts Doc note qu’un SFB (<span lang="en">same-finger
bigram</span>) qui s’étend sur deux rangées, comme `my`, est pire qu’un SFB entre
deux touches voisines.

Presser deux fois la même touche, comme dans `ll`, est une
[répétition d’une même touche](term:same-key-repeat) et non un SFB, car le doigt ne
se déplace pas. Le glossaire d’Ergo-L parle dans ce cas de bigramme de même touche
(SKB), et appelle SFU le taux de SFB d’un texte.

Dans l’analyseur d’Ergopti, un SFB est formé de deux touches consécutives et
différentes tapées par un même doigt, et se mesure en part des
[bigrammes](term:bigram) de touches sans l’espace. Deux touches d’un même pouce
comptent aussi. Son coût dépend du nombre de rangées franchies, et son
[trajet](term:same-finger-travel) est compté à part. Ergoptia propose aussi des
[hotstrings](term:hotstring) destinés à en éviter certains.

L’article [sur les SFB et la façon d’en avoir
peu](article:how-to-avoid-same-finger-bigrams) montre les plus fréquents, et ce que
change l’échange de deux lettres.

::demo{name="sfb-highlighter"}

---
type: post
slug: ergopti-remaining-same-finger-bigrams
locale: fr
translates: '7dcfd1d7dd01'
title: Les bigrammes de même doigt qui restent dans Ergopti
summary: Ergopti seule garde quelques paires tapées par un même doigt, et son auteur les nomme. CT est la moins pire des paires inévitables avec C, et PT se trouve dans le mot « optimisée » lui-même. EO et OE, absents du français, sont assez fréquents en anglais. Ergopti+ les supprime tous.
description: Les bigrammes de même doigt que garde la disposition Ergopti, CT, PT, EO et OE, pourquoi ils ont été acceptés, et comment Ergopti+ les supprime.
keywords:
  - sfb ergopti
  - bigrammes de même doigt ergopti
  - défauts de la disposition ergopti
  - ergopti sfb ct
---

Un [bigramme de même doigt](term:same-finger-bigram) (SFB) est une suite de deux touches
tapées par le même doigt. Toutes les dispositions en ont : la question est de savoir
lesquels. L’auteur d’Ergopti énumère ceux que garde la disposition seule. La façon de
les compter est expliquée dans [Comment l’analyseur d’Ergopti compte les SFB et les
SFS](post:how-we-measure-sfb). Leur part mesurée est de
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}} sur l’échantillon de Wikipédia en français
et de {{data:analysis.ergopti.sfb.en_wikipedia_1m}} sur celui en anglais.

## CT, le moins pire des choix pour C

CT engendre beaucoup de SFB. Mais C forme de toute manière un SFB avec l’une des
quatre consonnes de la [rangée de repos](term:home-row) droite : c’est inévitable. CT
est l’une des combinaisons les moins pires, car en fréquence d’apparition, les quatre
paires se classent ainsi : **NC > CR > CT > SC**.

## PT, dans le mot « optimisée »

PT se tape aussi avec un seul doigt. Comme le dit l’auteur, il est triste de penser
que pour quelqu’un qui utilise une disposition o**pt**imisée, l’écriture même de ce
mot ne l’est pas.

## EO et OE en anglais

EO et OE n’existent pas en français. Ils sont en revanche assez fréquents en anglais,
comme dans <span lang="en">people</span> et <span lang="en">does</span>.

## Avec Ergopti+, ils disparaissent

Tous ces SFB sont résolus par [Ergopti+](post:what-ergopti-plus-adds), y compris de
plus rares qui ne sont pas cités ici. C’est ce que rendent possible sa touche de
répétition ★ et sa touche virgule.

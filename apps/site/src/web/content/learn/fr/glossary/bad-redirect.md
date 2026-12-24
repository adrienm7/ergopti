---
type: term
slug: bad-redirect
locale: fr
translates: '41c5d8f87290'
title: Mauvaise redirection
term: Mauvaise redirection
aliases: [redirection faible, redirection sans index, bad redirect, weak redirect]
summary: Une mauvaise redirection est une redirection, c’est-à-dire trois touches de suite sous une même main avec un changement de direction, où l’index ne tape aucune des trois.
description: Ce qu’est une mauvaise redirection, pourquoi l’absence de l’index la rend pénible et comment les analyseurs la comptent.
---

L’index est le doigt le plus agile, et c’est souvent lui qui sert d’appui quand
le mouvement change de direction. Sans lui, l’auriculaire, l’annulaire et le
majeur doivent faire demi-tour entre eux, ce que beaucoup de personnes trouvent
difficile. Le Keyboard Layouts Doc signale que l’on parle parfois de
redirections « faibles » ou « mauvaises ». Il ajoute qu’elles ne gênent pas
forcément les personnes dont les doigts sont bien indépendants, par exemple
grâce à la pratique d’un instrument.

En QWERTY, `sad` et `ads` se tapent avec l’annulaire, l’auriculaire et le majeur
gauches : ce sont donc de mauvaises redirections. Dans `era`, l’index tape le R,
et c’est une simple [redirection](term:redirect).

Les outils qui la comptent s’accordent sur la définition. Pour Oxeylyzer, aucune
des touches n’est tapée par l’index ; pour le site de Cyanophage, aucun des
doigts n’est l’index. Le glossaire d’Ergo-L parle d’une redirection sans
l’index, « l’un des pires enchainements faisables »{fr: one of the worst
sequences} sur un clavier. L’analyseur du même projet compte d’ailleurs le taux
de mauvaises redirections parmi ses cinq critères principaux.

Dans l’analyseur d’Ergopti, `redirect_bad` compte les redirections sans l’index.
Chacune compte aussi dans `redirect`, et les deux font baisser le score.

::demo{name="roll-visualiser"}

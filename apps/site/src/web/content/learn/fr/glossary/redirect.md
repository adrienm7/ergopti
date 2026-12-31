---
type: term
slug: redirect
locale: fr
translates: '935dc6c3f17f'
title: Redirection
term: Redirection
aliases: [changement de direction, redirect, redir]
summary: Une redirection est un trigramme tapé d’une seule main où les doigts changent de direction, vers l’intérieur puis vers l’extérieur, ou l’inverse.
description: Ce qu’est une redirection dans l’analyse des dispositions de clavier, avec des exemples en QWERTY, et comment les outils la comptent.
---

Dans une redirection, la main doit faire demi-tour au milieu d’une courte suite de
touches, ce que beaucoup trouvent malcommode. Toutes les sources citées sur cette
page donnent la même définition de base.

Voici des exemples en QWERTY, avec le doigté habituel. Celui du Keyboard Layouts Doc
est `sad` (S sous l’annulaire, A sous l’auriculaire, D sous le majeur), qui va vers
l’extérieur, puis vers l’intérieur. Dans genkey, c’est `sfd`, où `sf` va vers
l’intérieur et `fd` vers l’extérieur. Oxeylyzer cite `ads`, `pul` et `era`. Le
glossaire d’Ergo-L donne `d s f` et `k j l`, en AZERTY comme en QWERTY.

Selon le Keyboard Layouts Doc, la question de savoir s’il faut réduire les
redirections est en partie personnelle. Celles qui se passent de l’index sont
souvent jugées pires : ce sont les
[mauvaises redirections](term:bad-redirect).

Dans l’analyseur d’Ergopti, `redirect` est la part des
[trigrammes](term:trigram) de touches sans espace tapés d’une seule main et dont la
direction change. Aucun doigt ne doit y servir deux fois de suite. Plus la
valeur est basse, mieux c’est. Quand les doigts gardent la même direction, le
trigramme est un [roulement à trois touches](term:three-key-roll).

Les redirections qui se passent de l’index ont leur propre histoire, racontée dans [Redirections
et mauvaises redirections](article:redirects-and-bad-redirects-sturdy).

::demo{name="roll-visualiser"}

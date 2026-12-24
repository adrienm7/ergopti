---
type: term
slug: alternation
locale: fr
translates: 'fa98135a7978'
title: Alternance des mains
term: Alternance des mains
aliases: [alternance, alternance main gauche main droite, hand alternation, alternation]
summary: L’alternance des mains est la frappe d’un trigramme, c’est-à-dire de trois touches de suite, en changeant de main à chaque touche.
description: Ce qu’est l’alternance des mains dans l’analyse d’une disposition, pourquoi elle s’oppose aux roulements et comment les outils la comptent.
---

Pendant qu’une main presse une touche, l’autre peut se préparer à la suivante :
l’alternance donne donc un rythme régulier. Le glossaire d’Ergo-L note que la
disposition Dvorak la favorise, pour des raisons historiques liées aux machines
à écrire. En QWERTY, `and` est une alternance : A à gauche, N à droite, puis D à
gauche. Oxeylyzer donne `pen` et `ake` en exemple.

Les définitions se rejoignent pour l’essentiel. genkey compte les trigrammes où
l’on change de main à chaque touche. Oxeylyzer compte ceux dont la première et
la troisième touche sont sous une main et celle du milieu sous l’autre. Quand le
même doigt tape la première et la troisième, il en fait une catégorie à part,
jugée moins bonne (<span lang="en">alternates sfs</span>).

Tout est affaire de compromis, explique le Keyboard Layouts Doc : les
dispositions qui alternent davantage ont en général moins de
[roulements](term:roll) et moins de [redirections](term:redirect). Le bon
équilibre est une question de goût.

Dans l’analyseur d’Ergopti, `alternation` est la part des
[trigrammes](term:trigram) de touches où la main change les deux fois, sans
qu’un doigt se répète. Un réglage du score décide si elle rapporte des points.
Pour les séquences plus longues, il existe une autre mesure, celle des
[suites d’une même main](term:same-hand-run).

::demo{name="roll-visualiser"}

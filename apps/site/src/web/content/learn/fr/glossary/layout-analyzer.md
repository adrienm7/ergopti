---
type: term
slug: layout-analyzer
locale: fr
translates: 'b2ff0037bc20'
title: Analyseur de dispositions
term: Analyseur de dispositions
aliases: [analyseur, analyseur de clavier, layout analyser, layout analyzer]
summary: Un analyseur de dispositions est un programme qui mesure comment une disposition de clavier taperait un texte. Il relève par exemple les bigrammes de même doigt, les roulements et la charge des doigts.
description: Ce que fait un analyseur de dispositions de clavier, des exemples d’analyseurs publics et ce qui les distingue.
---

Un analyseur prend une disposition et un [corpus](term:corpus), tape en théorie
le corpus avec la disposition et compte ce qui se passe. Il relève les
[bigrammes de même doigt](term:same-finger-bigram) (deux touches de suite avec
le même doigt), les [ciseaux](term:scissor), les [roulements](term:roll), la
[charge des doigts](term:finger-load), etc.

Il existe plusieurs analyseurs publics, dont genkey (en ligne de commande) et
Oxeylyzer (une ligne de commande et une application de bureau, qui sait aussi
créer des dispositions). On trouve aussi l’analyseur d’Ergo-L sur ergol.org,
l’évaluation du Keyboard Layout Optimizer et l’outil d’analyse du projet Colemak
Mod-DH. Leurs définitions, leurs corpus et leurs claviers diffèrent, et la même
disposition n’obtient donc pas les mêmes chiffres partout. Une comparaison n’a
de sens qu’avec un seul outil et un seul corpus.

Ils ne s’accordent pas non plus sur l’intérêt de donner une note unique.
Oxeylyzer et genkey réunissent les mesures en une
[note pondérée](term:weighted-score), mais la documentation de genkey prévient
que la sienne est « un nombre très arbitraire »{en: a very arbitrary number}.
L’analyseur d’Ergo-L choisit de ne pas donner de note globale, et juge une
disposition sur son plus mauvais critère.

L’analyseur d’Ergopti tourne dans [Ergopti Lab](page:lab-compare), sur Windows,
macOS et Linux. Il tient compte des touches mortes, de Maj, d’AltGr et de
plusieurs claviers.

::demo{name="layout-compare"}

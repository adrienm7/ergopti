---
type: term
slug: weighted-score
locale: fr
translates: 'ca078cdcab87'
title: Note pondérée
term: Note pondérée
aliases: [note globale, score pondéré, note d’une disposition, weighted score, layout score]
summary: Une note pondérée est un nombre unique qui additionne les mesures d’une disposition, chacune multipliée par un poids qui dit combien elle compte.
description: Ce qu’est la note pondérée d’une disposition de clavier, pourquoi ses poids sont des choix, et comment Ergopti calcule la sienne.
---

Une note sert à classer des dispositions, et à un [optimiseur](term:layout-optimizer) pour
comparer ses essais. Les pénalités, comme les
[bigrammes de même doigt](term:same-finger-bigram), comptent contre une disposition ; les
récompenses, comme les [roulements](term:roll), comptent pour elle.

Les poids sont des opinions, et les sources le disent. La documentation de genkey qualifie
son score de « nombre très arbitraire »{en: a very arbitrary number}, à ne pas prendre pour
la qualité objective d’une disposition. Oxeylyzer laisse modifier chaque poids et enregistrer
ses réglages. L’analyseur d’Ergo-L ne donne aucune note globale et invoque la loi de
Goodhart : quand une mesure devient un objectif, elle cesse d’être une bonne mesure.

La note d’Ergopti additionne, pour chaque mesure, son poids multiplié par sa valeur. Le signe
est positif quand une valeur haute est meilleure, négatif quand c’est une valeur basse. Une
pénalité peut avoir un seuil en dessous duquel elle ne coûte rien. Certaines mesures sont
graduées, avec un facteur différent pour chaque type d’événement. Tous les poids peuvent être
changés dans [Ergopti Lab](page:lab-compare). Le résultat est aussi affiché sous la forme d’un
indice, où le QWERTY vaut 100 avec le même texte et les mêmes réglages.

::demo{name="layout-compare"}

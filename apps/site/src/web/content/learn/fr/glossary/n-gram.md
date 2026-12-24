---
type: term
slug: n-gram
locale: fr
translates: '87f25804ca74'
title: N-gramme
term: N-gramme
aliases: [n-grammes, unigramme, monogramme, n-gram, ngram]
summary: Un n-gramme est une suite de n éléments consécutifs d’un texte, par exemple des lettres, des touches ou des mots.
description: Ce qu’est un n-gramme, comment on compte les unigrammes, les bigrammes et les trigrammes, et à quoi ils servent aux analyseurs de dispositions.
---

Le « n » est la longueur de la suite. Un 1-gramme (ou unigramme) est un seul
caractère, un 2-gramme est un [bigramme](term:bigram) et un 3-gramme, un
[trigramme](term:trigram). En traitement automatique des langues, les n-grammes
sont souvent des suites de mots : le manuel de Jurafsky et Martin, par exemple,
donne <span lang="en">the water</span> comme bigramme. L’analyse des dispositions,
elle, s’intéresse aux n-grammes de caractères, ou des touches qui les tapent.

Dans le mot « taper », les bigrammes de lettres sont ta, ap, pe et er, et les
trigrammes sont tap, ape et per.

Compter les n-grammes d’un [corpus](term:corpus) fournit la matière première de la
plupart des mesures d’une disposition. Les unigrammes donnent la
[charge des doigts](term:finger-load) et l’usage des rangées. Les bigrammes
donnent les [bigrammes de même doigt](term:same-finger-bigram), les ciseaux et les
roulements à deux touches. Les trigrammes donnent les redirections, l’alternance
des mains et les [skipgrammes](term:skipgram).

L’analyseur d’Ergopti compte les n-grammes de caractères jusqu’à trois, en gardant
la casse et les espaces, et les coupe aux sauts de ligne et aux tabulations. Il en
déduit ensuite les n-grammes de touches : une touche morte suivie d’une lettre
ajoute ainsi ses propres paires de touches.

::demo{name="ngram-counter"}

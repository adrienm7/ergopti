---
type: term
slug: bigram
locale: fr
translates: '0235c9d72c59'
title: Bigramme
term: Bigramme
aliases: [digramme, '2-gramme', bigram, digram]
summary: Un bigramme est une suite de deux caractères ou de deux touches dans un texte.
description: Ce qu’est un bigramme et comment le compte des bigrammes sert à mesurer une disposition de clavier, avec des exemples.
---

Le mot anglais <span lang="en">the</span> contient deux bigrammes, th et he. Le
Keyboard Layouts Doc range th, he, in, an et ou parmi les plus courants de son
corpus anglais, mais l’ordre exact dépend du [corpus](term:corpus).

Les analyseurs de dispositions regardent les bigrammes parce que l’inconfort
naît le plus souvent entre deux appuis. Le même doigt peut servir deux fois de
suite ([bigramme de même doigt](term:same-finger-bigram)), ou deux doigts partir
vers des rangées opposées ([ciseau](term:scissor)). Ils peuvent aussi s’écarter
sur le côté ([extension latérale](term:lateral-stretch-bigram)) ou enchaîner un
[roulement](term:roll) de deux touches. Le glossaire d’Ergo-L définit simplement
le bigramme comme un enchaînement de deux touches.

Il en existe deux sortes. Un bigramme de caractères réunit deux lettres du
texte, un bigramme de touches réunit deux appuis. Ils diffèrent quand un
caractère demande plus d’un appui, par exemple une touche morte puis une lettre
pour « ê » sur certaines dispositions.

L’analyseur d’Ergopti mesure des bigrammes de touches, reconstitués à partir du
compte des caractères. La plupart de ses mesures sont des parts des bigrammes de
touches sans l’espace, car le pouce posé sur la barre d’espace ne gêne pas les
autres doigts.

::demo{name="ngram-counter"}

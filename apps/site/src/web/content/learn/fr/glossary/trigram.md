---
type: term
slug: trigram
locale: fr
translates: 'f0d2e0c2f43f'
title: Trigramme
term: Trigramme
aliases: [3-gramme, suite de trois lettres, trigram, 3-gram]
summary: Un trigramme est une suite de trois caractères ou de trois touches consécutifs dans un texte.
description: Ce qu’est un trigramme, et comment compter les trigrammes donne les roulements, l’alternance, les redirections et les skipgrammes.
---

« Les » est un trigramme ; « dans » en contient deux, dan et ans.

Certains motifs n’apparaissent que sur trois touches. Le Keyboard Layouts Doc explique
pourquoi ses statistiques sur le mouvement des mains reposent sur les trigrammes. Une suite
comme `dfdfdf` ne doit pas compter comme une foule de roulements, alors que c’est une seule
longue suite d’une même main. Les trigrammes donnent :

- l’[alternance des mains](term:alternation) : gauche, droite, gauche ;
- les [roulements](term:roll) de deux touches suivis d’un changement de main, et les
  [roulements à trois touches](term:three-key-roll) ;
- les [redirections](term:redirect) et les
  [mauvaises redirections](term:bad-redirect) ;
- les [skipgrammes de même doigt](term:same-finger-skipgram), à partir de la première et
  de la troisième touche.

Il existe bien plus de trigrammes différents que de bigrammes. D’après la documentation de
genkey, leur calcul ralentit beaucoup la génération de dispositions, si bien que l’outil
peut se limiter aux plus courants.

L’analyseur d’Ergopti compte les trigrammes de caractères sans franchir les sauts de ligne
ni les tabulations, puis en déduit les trigrammes de touches. Il les classe en roulements à
trois touches vers l’intérieur et vers l’extérieur, alternances, redirections, roulements
mixtes et trigrammes de même doigt.

::demo{name="ngram-counter"}

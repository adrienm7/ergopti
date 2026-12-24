---
type: term
slug: layout-optimizer
locale: fr
translates: 'a1b619024de9'
title: Optimiseur de dispositions
term: Optimiseur de dispositions
aliases: [optimiseur, générateur de dispositions, layout optimiser, layout optimizer]
summary: Un optimiseur de dispositions est un programme qui essaie de nombreux arrangements de touches et garde celui qui obtient le meilleur score selon un modèle choisi.
description: Ce que fait un optimiseur de dispositions de clavier, les méthodes de recherche qu’il utilise et ses limites.
---

Il y a bien trop d’arrangements pour les essayer tous : Carpalx note que 26
lettres sur 26 touches donnent déjà environ 4 × 10²⁶ dispositions. Les
optimiseurs s’appuient donc sur des heuristiques de recherche. Ils partent le
plus souvent d’une disposition aléatoire ou existante, échangent des touches et
gardent les changements qui améliorent une [note pondérée](term:weighted-score).

En voici quelques-uns :

- Oxeylyzer, avec ses commandes `generate` et `improve`, et la possibilité de
  fixer des touches à leur place.
- genkey, avec ses commandes `generate` et `improve`.
- Le Keyboard Layout Optimizer, avec un
  [recuit simulé](term:simulated-annealing) et un algorithme génétique. Son
  README conseille le recuit pour partir de zéro, et l’algorithme génétique pour
  rester proche d’une disposition existante.
- Carpalx, qui utilise le recuit simulé.

Un optimiseur ne vaut que ce que vaut son modèle. Comme les poids traduisent des
préférences, deux optimiseurs peuvent donner deux « meilleures » dispositions
très différentes.

L’optimiseur d’Ergopti, dans [Ergopti Lab](page:lab-optimise), note chaque essai
avec l’analyseur et échange les touches d’un bloc, avec leur niveau Maj. Par
défaut, il recherche par escalade à acceptation tardive
(<span lang="en">late-acceptance hill climbing</span>) ; le recuit simulé,
l’escalade simple, un algorithme génétique et la recherche tabou sont aussi
proposés.

L’article [sur l’optimisation d’une
disposition](article:what-is-keyboard-layout-optimization) explique toute la méthode, du
texte de départ jusqu’à la recherche.

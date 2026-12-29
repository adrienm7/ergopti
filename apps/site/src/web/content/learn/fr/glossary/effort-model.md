---
type: term
slug: effort-model
locale: fr
translates: '26f83ac152e7'
title: Modèle d’effort
term: Modèle d’effort
aliases: [effort de frappe, grille d’effort, coût des touches, effort model, effort grid]
summary: Un modèle d’effort est un ensemble de règles qui donne à chaque touche, ou à chaque suite de touches, un coût censé refléter la difficulté de la frappe.
description: Ce qu’est un modèle d’effort de frappe, comment Carpalx et Colemak Mod-DH construisent le leur et comment Ergopti estime l’effort.
---

Avant de comparer des dispositions, un [analyseur](term:layout-analyzer) doit
avoir une idée de ce qui est difficile. D’après Carpalx, le résultat d’une
recherche de disposition dépend du texte de départ, du modèle d’effort et de
l’algorithme de recherche. Des trois, c’est le modèle qui est le plus subjectif.

On rencontre surtout trois approches :

- La grille d’effort donne un coût à chaque touche, selon sa distance à la
  position de repos et le doigt utilisé. Le projet Colemak Mod-DH tire la sienne
  de la géométrie de la main et du clavier. Il précise qu’une analyse complète
  doit aussi tenir compte des bigrammes, de l’équilibre des doigts et des
  roulements.
- D’autres modèles donnent un coût aux séquences. Carpalx note des triades, des
  morceaux de texte de trois caractères, selon le trajet des doigts et des
  pénalités de main, de doigt et de rangée. S’y ajoute un terme appelé
  <span lang="en">stroke path</span>, qui décrit l’enchaînement des doigts.
- Plusieurs mesures séparées, réunies avec des poids, comme dans le Keyboard
  Layout Optimizer (coût des touches, répétitions d’un doigt, formes de
  mouvement, etc.).

L’analyseur d’Ergopti suit la troisième approche : son effort est la
[note pondérée](term:weighted-score) de ses mesures, sans grille unique. Il
donne aussi un effort à chaque mot fréquent, qui correspond aux points que
perdrait un texte fait de ce seul mot.

Ces approches ne s’accordent pas toujours sur une même disposition. L’article [SFB ou
effort](article:sfb-versus-effort) en montre deux qui gagnent avec un type de modèle et
perdent avec l’autre.

::demo{name="layout-compare"}

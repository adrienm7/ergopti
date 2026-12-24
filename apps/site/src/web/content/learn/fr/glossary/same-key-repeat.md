---
type: term
slug: same-key-repeat
locale: fr
translates: 'cc206403f1d4'
title: Répétition d’une même touche
term: Répétition d’une même touche
aliases: [lettre double, bigramme de même touche, same-key repeat, same-key bigram, SKB]
summary: Une répétition d’une même touche est une paire d’appuis consécutifs sur la même touche, comme pour taper une lettre double.
description: Ce qu’est une répétition d’une même touche, pourquoi ce n’est pas un bigramme de même doigt, et ce qu’en font les touches de répétition.
---

Les lettres doubles, comme le `ll` de « belle » ou le `nn` de « année », sont des
répétitions d’une même touche. Le doigt reste sur sa touche et appuie de nouveau,
sans aucun trajet. C’est pourquoi les analyseurs les séparent des
[bigrammes de même doigt](term:same-finger-bigram), qui demandent un déplacement.

Le glossaire d’Ergo-L parle de bigramme de même touche (SKB) et appelle SKU son taux
dans un texte. Il note que ce taux dépend surtout du texte et non de la disposition,
même si les touches mortes peuvent l’augmenter. Dans genkey, une petite valeur
« key travel » s’ajoute pour que les lettres doubles, dont la distance est nulle,
comptent tout de même un peu dans la vitesse des doigts.

Dans l’analyseur d’Ergopti, `repeat` est la part des [bigrammes](term:bigram) de
touches qui pressent deux fois la même touche. Elle est affichée, mais n’a aucun
poids dans la note. Certaines dispositions et certains micrologiciels de clavier
ajoutent une [touche de répétition](term:repeat-key) ou une
[touche magique](term:magic-key) sous un autre doigt. Une lettre double se tape alors
avec deux doigts au lieu d’un.

::demo{name="repeat-key-demo"}

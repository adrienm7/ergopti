---
type: term
slug: simulated-annealing
locale: fr
translates: '2eea9a9cdbe8'
title: Recuit simulé
term: Recuit simulé
aliases: [algorithme du recuit simulé, recuit, simulated annealing, SA]
summary: Le recuit simulé est une méthode de recherche qui accepte parfois une solution moins bonne, de moins en moins souvent avec le temps. Elle peut ainsi sortir des optimums locaux en cherchant un minimum.
description: Ce qu’est le recuit simulé, d’où il vient, et comment les optimiseurs de dispositions de clavier l’utilisent.
---

Le nom vient du recuit des métallurgistes : un métal refroidi lentement se stabilise
dans un état de basse énergie. Kirkpatrick, Gelatt et Vecchi ont décrit cette méthode
d’optimisation dans la revue Science en 1983, par analogie avec la mécanique
statistique.

Pour un clavier, le principe est simple. On part d’une disposition, on échange deux
touches et on calcule la différence de note. Une disposition meilleure est toujours
gardée. Une moins bonne l’est avec une probabilité qui dépend de l’écart et d’une
« température ». Celle-ci est élevée au début, ce qui laisse passer beaucoup de
mauvais échanges, puis elle baisse par paliers et la recherche se stabilise. Accepter
quelques mauvais coups permet ainsi de quitter une disposition qu’aucun échange
isolé ne peut améliorer.

Carpalx cherche ses dispositions par recuit simulé. Le Keyboard Layout Optimizer le
propose aussi, et son README affirme que c’est cette méthode qui donne les meilleures
dispositions en partant de zéro.

Dans l’[optimiseur](term:layout-optimiser) d’Ergopti, le recuit est l’une des cinq
méthodes, mais pas celle par défaut. Il mesure la dégradation moyenne de 24 échanges
au hasard et en déduit une température de départ qui accepte un tel échange une fois
sur deux. La température baisse ensuite de façon géométrique jusqu’au millième de cette
valeur.

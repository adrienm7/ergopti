---
type: term
slug: dead-key
locale: fr
translates: '00f4341a9415'
title: Touche morte
term: Touche morte
aliases: [touche d’accent, touche muette, dead key, non-spacing key]
summary: Une touche morte n’écrit rien par elle-même, mais modifie le caractère tapé juste après, le plus souvent en lui ajoutant un accent.
description: Ce qu’est une touche morte, comment Windows, macOS et Linux la gèrent et ce qui se passe quand la lettre suivante ne peut pas prendre l’accent.
---

Une touche morte attend. Quand on la presse, rien n’apparaît, et c’est la touche
suivante qui sort transformée. Sur la disposition française
[AZERTY](term:azerty), la touche à droite du P est un accent circonflexe mort :
`^` puis `e` donne `ê`.

La documentation de Microsoft prend l’exemple de l’accent circonflexe du clavier
allemand. Si la touche suivante ne peut pas prendre l’accent, Windows écrit
l’accent, puis la lettre, comme deux caractères séparés. Une touche morte suivie
d’Espace donne en général l’accent seul.

Sur Mac, la disposition ABC d’Apple place les touches mortes sous la touche
Option : Option-N prépare un tilde, et `a` donne alors `ã`. Le Visualiseur de
clavier les entoure en orange. Sur Linux, une touche morte envoie un keysym,
c’est-à-dire un symbole de touche, comme `dead_grave`. La table Compose, celle
qu’utilise aussi la [touche Compose](term:compose-key), dit ce que donne chaque
séquence.

Une disposition peut placer des touches mortes à n’importe quel
[niveau](term:shift-level), souvent sous [AltGr](term:altgr). Elles économisent
des touches, puisqu’une seule touche d’accent sert à toutes les voyelles. En
contrepartie, chaque lettre accentuée demande un appui de plus, et le résultat
surprend quand on voulait seulement l’accent.

L’article [Touches mortes, 1DFH et accents
directs](article:dead-keys-1dfh-and-direct-accents) compare ce choix aux autres solutions
des dispositions françaises.

::demo{name="dead-key-demo"}

---
type: term
slug: compose-key
locale: fr
translates: 'dfdf2ba8bacc'
title: Touche Compose
term: Touche Compose
aliases: [touche de composition, Compose, Multi key, Compose key]
summary: La touche Compose commence une courte suite de touches ordinaires, comme Compose, puis ~, puis n, que le système transforme en un seul caractère spécial, comme ñ.
description: Ce qu’est la touche Compose, d’où elle vient, comment Linux définit ses séquences et ce qui la distingue d’une touche morte.
---

Contrairement à une [touche morte](term:dead-key), la touche Compose ne modifie
pas la touche suivante : elle ouvre une courte séquence. On presse Compose, on
la relâche, on tape deux touches ordinaires ou plus, et le système remplace le
tout par un seul caractère. Compose, `~`, `n` donne `ñ` ; Compose, `o`, `c`
donne `©` dans la table anglaise courante.

Le terminal VT220 de Digital Equipment Corporation avait déjà une touche nommée
<span lang="en">Compose Character</span>, qui ouvrait une séquence de ce genre.
Aujourd’hui, Compose vit surtout sur Linux et sur les autres systèmes qui
utilisent les bibliothèques du système de fenêtrage X. La page de manuel
`Compose` décrit le format du fichier : chaque ligne indique les
[keysyms](term:keysym) attendus, c’est-à-dire les symboles produits par les
touches, puis le résultat. On peut ajouter ses propres règles dans
`~/.XCompose`, et y inclure la table du système avec `include "%L"`.

La plupart des claviers de PC n’ont pas de touche Compose. On en désigne donc
une dans les réglages du clavier, souvent Alt droite, Menu ou Verr. Maj, grâce à
une option [XKB](term:xkb). Sur Windows, un outil tiers comme WinCompose en
ajoute une.

Compose se retient facilement (`'` et `e` pour `é`), mais reste plus lente
qu’une touche directe ou qu’une touche morte, car chaque caractère demande au
moins trois appuis.

::demo{name="compose-key-demo"}

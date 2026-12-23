---
type: term
slug: split-keyboard
locale: fr
translates: 'b9dd343eea12'
title: Clavier en deux parties
term: Clavier en deux parties
aliases: [clavier split, clavier séparé, clavier scindé, split keyboard, split ergonomic keyboard]
summary: Un clavier en deux parties répartit ses touches en deux moitiés, une pour chaque main, que l’on peut placer et orienter chacune selon ses épaules et ses poignets.
description: Ce qu’est un clavier en deux parties, comment ses moitiés fonctionnent ensemble, et ce que disent les études d’ergonomie.
---

Sur un clavier d’un seul tenant, les deux mains se rejoignent au milieu, et les poignets
plient donc souvent vers l’extérieur : c’est la
[déviation ulnaire](term:ulnar-deviation). Wikipédia décrit les claviers en deux
parties comme des claviers qui « regroupent les touches en deux sections ou
plus »{en: group keys into two or more sections}. Le plus souvent, l’angle et l’espace
entre les moitiés servent à garder les poignets plus droits. Sur certains, les deux
moitiés sont fixées dans un même boîtier ; sur d’autres, elles sont complètement
séparées, et chacune peut se placer en face de son épaule. Beaucoup peuvent aussi se
[relever au centre](term:tenting), en surélevant leurs bords intérieurs.

Deux moitiés séparées doivent communiquer. Avec [QMK](term:qmk), chacune a son propre
contrôleur : l’une se branche en USB, et l’autre se relie à elle par un câble, par
exemple TRRS. Avec [ZMK](term:zmk), une moitié est la « centrale » : elle exécute la
[keymap](term:keymap) et parle à l’ordinateur, tandis que les autres lui envoient la
position des touches, souvent en Bluetooth.

Ces claviers ont souvent des [colonnes décalées](term:columnar-stagger) et des
[touches de pouce](term:thumb-cluster), mais ce n’est pas une obligation. Seul le
matériel change : la [disposition de clavier](term:keyboard-layout) reste la même.
L’OSHA note que la recherche ne montre pas de façon concluante que les claviers
alternatifs évitent la gêne ou les blessures. Si taper fait mal, mieux vaut donc en
parler à un professionnel de santé. Les articles
[Claviers orthogonaux, à colonnes décalées et en deux parties](article:what-are-ortholinear-and-split-keyboards)
et [Ergonomie du clavier et RSI : que disent les études ?](article:typing-ergonomics-and-rsi) vont plus loin.

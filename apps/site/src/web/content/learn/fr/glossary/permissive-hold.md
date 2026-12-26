---
type: term
slug: permissive-hold
locale: fr
translates: '80fa76f7ea62'
title: Permissive Hold
term: Permissive Hold
aliases: [PERMISSIVE_HOLD, balanced, tap-hold-release]
summary: Permissive Hold est une règle des touches tap-hold qui choisit l’appui long dès qu’une autre touche est pressée puis relâchée pendant que la première est enfoncée. Ce choix se fait même avant la fin du délai d’appui.
description: Ce que fait Permissive Hold, ce qui le distingue de Hold On Other Key Press, et ses noms dans QMK, ZMK et kanata.
---

Sur une touche tap-hold, un appui bref et un appui long font deux choses. Pour les
départager, Permissive Hold regarde l’ordre dans lequel les touches sont relâchées.
Une seule question compte : une autre touche a-t-elle été pressée et relâchée pendant
que la touche tap-hold était enfoncée ?

L’exemple classique est une touche [layer-tap](term:layer-tap) qui donne A sur un
appui bref et une couche quand elle est maintenue. Sur cette couche, L est la flèche
droite. On presse A, on presse L, on relâche L, puis on relâche A, le tout avant la
fin du [délai d’appui](term:tapping-term).

- **QMK d’origine** : A compte comme un appui bref, et le résultat est « al ».
- **Permissive Hold** : L tient tout entière dans l’appui sur A. C’est donc un appui
  long, et le résultat est la flèche droite.

Si A est relâchée avant L, comme dans un roulement rapide « a, l », Permissive Hold
garde l’appui bref. C’est pourquoi cette règle convient à une frappe rapide : les
roulements restent des lettres, tandis qu’une combinaison voulue (maintenir,
presser, relâcher) devient un raccourci.

Chaque outil lui donne un nom :

| Outil  | Nom                       |
| ------ | ------------------------- |
| QMK    | `#define PERMISSIVE_HOLD` |
| ZMK    | `flavor = "balanced"`     |
| kanata | `tap-hold-release`        |

D’après la documentation de ZMK, sa variante « balanced » est semblable au Permissive
Hold de QMK. Une règle voisine, plus rapide à trancher, est [Hold On Other Key
Press](term:hold-on-other-key-press), à laquelle il suffit qu’une autre touche soit
pressée. Sur Windows et Linux, Ergoptia applique la même idée à Espace, Entrée et aux
autres touches de frappe auxquelles elle peut donner un appui long. Si la touche tapée
pendant ce temps est relâchée la première, c’est un appui long.

::demo{name="tap-hold-timeline"}

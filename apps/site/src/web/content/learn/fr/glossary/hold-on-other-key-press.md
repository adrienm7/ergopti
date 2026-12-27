---
type: term
slug: hold-on-other-key-press
locale: fr
translates: '386b2baaa49b'
title: Hold On Other Key Press
term: Hold On Other Key Press
aliases:
  [
    appui long dès qu’une autre touche est pressée,
    HOLD_ON_OTHER_KEY_PRESS,
    hold-preferred,
    tap-hold-press
  ]
summary: Hold On Other Key Press est une règle de tap-hold qui choisit l’appui long dès qu’une autre touche est pressée pendant que la touche tap-hold est enfoncée.
description: Ce que fait la règle Hold On Other Key Press, où elle convient, pourquoi elle gêne quand on tape vite et ses noms dans QMK, ZMK et kanata.
---

Une touche [tap-hold](term:tap-hold) fait deux choses, l’une sur un appui bref
et l’autre sur un appui long. Cette règle tranche tôt : dès qu’une autre touche
est pressée pendant qu’elle est maintenue, c’est un appui long, sans attendre la
fin du [délai d’appui](term:tapping-term) ni aucun relâchement.

La documentation de QMK donne un exemple où A est un layer-tap : une lettre sur
un appui bref, une couche sur un appui long. On presse A, on presse L, on
relâche A, puis on relâche L, le tout rapidement. Par défaut, A compte comme un
appui bref. Avec [Permissive Hold](term:permissive-hold) aussi, parce que L n’a
pas été relâchée pendant l’appui sur A. Avec Hold On Other Key Press, A est un
appui long.

| Outil  | Nom                               |
| ------ | --------------------------------- |
| QMK    | `#define HOLD_ON_OTHER_KEY_PRESS` |
| ZMK    | `flavor = "hold-preferred"`       |
| kanata | `tap-hold-press`                  |

ZMK utilise ce comportement par défaut pour son mod-tap (un modificateur sur
l’appui long). Sa documentation dit qu’il « peut bien convenir à une touche
Ctrl/Échap »{en: may work well for a ctrl/escape key}, mais pas forcément aux
[modificateurs sur la rangée de repos](term:home-row-mods). En effet, quand on
tape vite, on presse souvent la lettre suivante avant d’avoir relâché la
précédente, et cette règle prend ce chevauchement pour un modificateur.

Elle convient aux touches que l’on enchaîne rarement avec d’autres, comme Verr. Maj
transformé en Ctrl ou Échap. Sur une touche comme Verr. Maj, Ergoptia active le
modificateur dès que la touche est enfoncée, si bien qu’un raccourci fonctionne tout de
suite. Elle ne donne l’appui bref que si la touche est relâchée seule, avant son délai.

::demo{name="tap-hold-timeline"}

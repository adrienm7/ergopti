---
type: term
slug: tapping-term
locale: fr
translates: 'c4004c1068b2'
title: Délai d’appui
term: Délai d’appui
aliases: [seuil d’appui long, durée d’appui, tapping term, tapping-term-ms, hold timeout]
summary: Le délai d’appui est la limite de temps, en millisecondes, qui sépare un appui bref d’un appui long sur une touche tap-hold.
description: Ce qu’est le délai d’appui (tapping term), sa valeur habituelle, comment le régler, et ce qui se passe quand il est trop court ou trop long.
---

Sur une touche [tap-hold](term:tap-hold), un appui bref et un appui long font deux
choses : il faut donc une limite entre les deux. Relâcher la touche avant cette limite
donne l’appui bref, la garder enfoncée au-delà donne l’appui long. Cette limite est le
délai d’appui.

Il est de 200 ms par défaut dans QMK (`TAPPING_TERM`) comme dans ZMK
(`tapping-term-ms`). D’après QMK, il se règle aussi touche par touche. Des touches
spéciales, celles du « dynamic tapping term », permettent même de l’ajuster en direct
avant de recopier la valeur dans sa configuration. [Kanata](term:kanata) prend ce délai comme
un nombre dans chaque action `tap-hold`. [Ergoptia](page:ergoptia-features) utilise un
seul délai général, de {{data:tap_hold.ergoptia.default_activation_ms}} ms par défaut,
modifiable pour toutes les touches ou pour chacune.

La documentation de QMK donne les signes d’un mauvais réglage :

- **Trop court** : l’appui long se déclenche par accident pendant la frappe.
- **Trop long** : des caractères en trop apparaissent alors qu’on voulait maintenir une
  couche.

À lui seul, le temps est un critère grossier. En tapant vite, on presse la touche
suivante avant d’avoir relâché la première. La plupart des outils ajoutent donc des
règles fondées sur les autres touches, comme
[Permissive Hold](term:permissive-hold) et
[Hold On Other Key Press](term:hold-on-other-key-press), qui décident avant la fin du
délai. Les [modificateurs sur la rangée de repos](term:home-row-mods) (home-row mods)
ont souvent besoin d’un délai plus long que les touches de pouce.

::demo{name="tap-hold-timeline"}

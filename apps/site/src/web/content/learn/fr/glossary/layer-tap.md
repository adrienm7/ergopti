---
type: term
slug: layer-tap
locale: fr
translates: '7c38b9ac4c81'
title: Layer-tap
term: Layer-tap
aliases: [touche layer-tap, appui long pour une couche, layer tap, LT]
summary: Un layer-tap est une touche tap-hold qui tape une touche ordinaire sur un appui bref et active une couche tant qu’on la maintient.
description: Ce qu’est une touche layer-tap, comment QMK, ZMK et Ergoptia l’utilisent et pourquoi elle convient bien aux pouces.
---

Un layer-tap fonctionne comme un [mod-tap](term:mod-tap), mais l’appui long
active une [couche](term:layer) au lieu d’un modificateur. Un appui bref donne
la touche habituelle ; quand on la maintient, les autres touches changent de
rôle jusqu’à ce qu’on la relâche.

Dans QMK, il s’écrit `LT(layer, kc)`, qui « active momentanément la couche quand
la touche est maintenue, et envoie kc sur un appui bref »{en: momentarily
activates layer when held, and sends kc when tapped}. Avec `LT(1, KC_SPC)`, on
obtient ainsi Espace sur un appui bref et la couche 1 sur un appui long. Dans
ZMK, il s’écrit `&lt 1 SPACE`, et son mode par défaut est « tap-preferred ».
Seul le [délai d’appui](term:tapping-term) compte alors, si bien qu’une autre
touche pressée rapidement n’active pas la couche par accident.

Les layer-taps se placent le plus souvent sous les pouces. Espace, Entrée ou
Retour arrière restent où ils sont, et le même pouce ouvre une
[couche de navigation](term:navigation-layer), une
[couche numérique](term:number-layer) ou une
[couche de symboles](term:symbol-layer). Le revers, c’est qu’un layer-tap sur
Espace peut avaler une espace quand on tape vite. C’est pour cela que les outils
ont des règles pour les touches frappées dans le fil du texte.

[Ergoptia](page:ergoptia-features) offre la même chose par logiciel. Sur Windows et
Linux, Alt gauche donne par défaut Retour arrière sur un appui bref et maintient la
couche de navigation sur un appui long. Pour Espace, Entrée, Tab, Retour arrière, Suppr
et Échap, quand ils ont un appui long, elle attend les touches suivantes sur Windows et
Linux. Si deux autres touches sont frappées avant qu’aucune ne soit relâchée, c’est que
l’on est en train d’écrire : c’est donc un appui bref.

::demo{name="layer-switcher"}

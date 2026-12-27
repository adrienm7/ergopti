---
type: term
slug: tap-hold
locale: fr
translates: 'd4882224014b'
title: Tap-hold
term: Tap-hold
aliases: [touche tap-hold, touche à double fonction, dual-role key, dual-function key, hold-tap]
summary: Une touche tap-hold est une touche où un appui bref et un appui long font deux choses, l’appui long donnant souvent un modificateur ou une couche.
description: Ce qu’est une touche tap-hold, comment un clavier distingue l’appui bref de l’appui long, et comment QMK, ZMK, kanata et Ergoptia la réalisent.
---

Une touche tap-hold a deux rôles à elle seule. Verr. Maj, par exemple, peut taper Entrée
sur un appui bref et jouer le rôle de Ctrl quand elle est maintenue. Les touches qui
sont déjà sous les doigts en font ainsi davantage, et les mains bougent moins.

Le plus difficile est de trancher. Au moment où la touche est pressée, le clavier ne
peut pas encore savoir laquelle des deux actions est voulue. Il attend donc l’un de ces
signaux :

- **Le temps** : relâchée avant la fin du [délai d’appui](term:tapping-term), la touche
  compte comme un appui bref ; encore enfoncée après, comme un appui long.
- **Les autres touches** : une autre touche est pressée, ou pressée puis relâchée,
  pendant que la touche tap-hold est enfoncée. Des règles comme
  [Permissive Hold](term:permissive-hold) et
  [Hold On Other Key Press](term:hold-on-other-key-press) s’en servent pour décider plus
  tôt.

QMK parle de « touches à double rôle »{en: dual-role keys}. Il propose le
[mod-tap](term:mod-tap), dont l’appui long donne un modificateur, et le
[layer-tap](term:layer-tap), dont l’appui long donne une couche. ZMK appelle ce
comportement « hold-tap » et laisse choisir une variante pour la décision.
[Kanata](term:kanata) fait la même chose par logiciel, avec `tap-hold`,
`tap-hold-press` et `tap-hold-release`.

[Ergoptia](page:ergoptia-features) le fait aussi par logiciel, avec AutoHotkey sur
Windows et avec son propre moteur evdev sur Linux. Sur macOS, un moteur Karabiner livré
avec l’application tourne en arrière-plan. Par défaut, sur Windows et Linux, Verr. Maj
tape Entrée sur un appui bref et maintient Ctrl sur un appui long, et Alt gauche tape
Retour arrière ou maintient la [couche de navigation](term:navigation-layer). Les
tap-holds concernent les modificateurs et les touches du bord (Verr. Maj, Maj, Ctrl,
Alt, Espace, Entrée, Retour arrière…). Pour les lettres, Ergoptia propose les [modificateurs
sur la rangée de repos](term:home-row-mods), désactivés par défaut.

::demo{name="tap-hold-timeline"}

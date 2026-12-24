---
type: term
slug: karabiner-elements
locale: fr
translates: '190fbc6c96df'
title: Karabiner-Elements
term: Karabiner-Elements
aliases: [Karabiner, remapper le clavier d’un Mac]
summary: Karabiner-Elements est un outil gratuit de personnalisation du clavier pour macOS. Il remappe les touches avec des règles simples, une touche contre une autre, ou avec des règles complexes écrites en JSON.
description: Ce que fait Karabiner-Elements sur macOS, la différence entre ses modifications simples et complexes, et les outils voisins.
---

Son site le présente comme « un outil de personnalisation du clavier puissant et
stable pour macOS »{en: a powerful and stable keyboard customizer for macOS}. Il
est gratuit, placé dans le domaine public, et fonctionne sur les Mac à puce
Intel comme Apple.

Il a deux niveaux de règles :

- **Les modifications simples** changent une touche en une autre, par exemple
  Verr. Maj en Échap. Elles se règlent dans la fenêtre de l’application, sans
  code.
- **Les modifications complexes** sont des règles en JSON. Elles peuvent
  dépendre des touches maintenues, de l’application au premier plan ou de la
  durée d’un appui. C’est ce qui rend possibles les touches
  [tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses.
  Beaucoup de règles toutes prêtes s’importent depuis internet, comme les
  flèches à la manière de Vi.

Karabiner-Elements agit sur les événements de touche, et non sur les caractères.
Pour changer la lettre que tape une touche, un
[fichier .keylayout](term:keylayout-file) est souvent plus propre. Et pour
ajouter des fonctions de texte comme les [hotstrings](term:hotstring), qui
développent des abréviations, on se tourne vers d’autres programmes, comme
[Hammerspoon](term:hammerspoon).

D’autres outils s’appuient sur une partie de Karabiner : le README de
[kanata](term:kanata) demande aux utilisateurs de macOS d’installer d’abord son
pilote. Sur Windows, on utilise souvent [AutoHotkey](term:autohotkey) pour des
besoins semblables.

Ergoptia sait lire une configuration de Karabiner-Elements. L’article [sur la reprise
des remappages](article:how-to-import-key-remaps) dit ce qui peut être reproduit.

---
type: term
slug: layer
locale: fr
translates: 'e28e6b5e7493'
title: Couche
term: Couche
aliases: [couche de clavier, couches, layer, keyboard layer]
summary: Une couche est un jeu complet de rôles pour les touches, qui s’active par-dessus les touches normales et leur fait taper d’autres caractères ou lancer d’autres commandes.
description: Ce qu’est une couche de clavier, comment les couches s’empilent dans QMK, ZMK et kanata, et comment Ergoptia en ajoute une par logiciel.
---

Grâce aux couches, peu de touches suffisent à beaucoup de choses. La touche Fn
d’un ordinateur portable en est un bon exemple. Tant qu’on la maintient, la
rangée du haut règle le volume et la luminosité au lieu de donner F1 à F12. Les
claviers compacts et les [claviers en deux parties](term:split-keyboard)
comptent sur les couches, car ils n’ont pas assez de touches pour tout.

On accède à une couche de plusieurs façons :

- **Momentanée** : elle n’est active que tant qu’une touche est maintenue (`MO`
  dans QMK, `&mo` dans ZMK).
- **À bascule** : un appui l’active, le suivant la coupe (`TG`, `&tog`).
- **Tap-hold** : une touche [layer-tap](term:layer-tap) tape une lettre sur un
  appui bref et maintient la couche sur un appui long.
- **Pour une seule touche** : elle ne vaut que pour la touche suivante, comme
  avec une [touche rémanente](term:one-shot-key).

Les couches s’empilent. QMK et ZMK peuvent en activer plusieurs à la fois,
au-dessus de la [couche de base](term:base-layer). Une touche laissée
« transparente » sur une couche prend le rôle qu’elle a sur la couche d’en
dessous.

Un [niveau](term:shift-level) est une couche que le système gère lui-même : Maj et AltGr
en changent sans aucun logiciel supplémentaire. Les autres couches demandent un
micrologiciel ([QMK](term:qmk), [ZMK](term:zmk)) ou un programme de remappage comme
[kanata](term:kanata). [Ergoptia](page:ergoptia) ajoute par logiciel une [couche de
navigation](term:navigation-layer) sur Windows, macOS et Linux
{{data:platforms.ergoptia.linux.badge}}, active par défaut tant qu’Alt gauche (Commande
gauche sur un Mac) est maintenue.

::demo{name="layer-switcher"}

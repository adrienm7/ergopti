---
type: term
slug: modifier-key
locale: fr
translates: '8e00050f96d9'
title: Touche de modification
term: Touche de modification
aliases: [modificateur, modifier key, mod]
summary: Une touche de modification, ou modificateur, change l’effet des autres touches tant qu’elle est maintenue ou après avoir été pressée. C’est le cas de Maj, Ctrl, Alt, AltGr ou Commande.
description: Ce que sont les touches de modification, les trois façons dont elles peuvent être actives, et comment un clavier personnalisé les rapproche des doigts.
---

Il y a deux familles de modificateurs. Les uns choisissent un autre caractère :
avec Maj ou [AltGr](term:altgr), une touche passe à un autre
[niveau](term:shift-level), et `a` devient `A` ou `æ`. Les autres transforment une
touche en commande : c’est le rôle de Ctrl, d’Alt et de la touche Windows, ou de
Commande et d’Option sur un Mac. Ctrl+C copie au lieu de taper `c`.

La documentation de xkbcommon distingue trois façons pour un modificateur d’être
actif :

- **enfoncé** : seulement tant qu’on le maintient, comme Maj d’habitude ;
- **rémanent** : d’un appui jusqu’à la prochaine touche qui n’est pas un
  modificateur, comme une [touche rémanente](term:one-shot-key) ;
- **verrouillé** : d’un appui jusqu’à l’appui suivant, comme Verr. Maj.

Sur un clavier ordinaire, les modificateurs sont sur les bords. Ce sont donc les
auriculaires qui font l’essentiel du travail, souvent en s’étirant. Une
configuration personnalisée peut les déplacer. Une touche
[mod-tap](term:mod-tap), par exemple, est un modificateur quand on la maintient et
une lettre quand l’appui est bref. C’est le principe des
[modificateurs sur la rangée de repos](term:home-row-mods) (home-row mods). Un
micrologiciel comme QMK s’en charge dans le clavier lui-même ;
[Ergoptia](page:ergoptia) le fait par logiciel, en donnant par exemple le rôle de
Ctrl à Verr. Maj maintenue.

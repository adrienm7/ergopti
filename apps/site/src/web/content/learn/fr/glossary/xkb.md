---
type: term
slug: xkb
locale: fr
translates: '4326e8810ef7'
title: XKB
term: XKB
aliases: [clavier Linux XKB, X Keyboard Extension, xkeyboard-config, libxkbcommon]
summary: XKB, l’extension clavier de X (X Keyboard Extension), est un système utilisé par Linux et d’autres bureaux de type Unix. Il décrit les dispositions de clavier et transforme les appuis en symboles.
description: Ce qu’est XKB, comment sa keymap se construit à partir de règles, modèles, dispositions, variantes et options, et d’où viennent les fichiers XKB d’Ergopti.
---

XKB est né comme une extension du système de fenêtres X. Son format texte est aussi lu par la
bibliothèque libxkbcommon. Sur Linux, tout s’enchaîne ainsi : le noyau signale un
[code de touche](term:keycode) evdev, et XKB lui ajoute 8 pour obtenir le sien. La
[keymap](term:keymap) en fait ensuite un [keysym](term:keysym), qu’un programme transforme en
texte.

Une keymap a quatre parties : `xkb_keycodes`, `xkb_types` (comment les modificateurs
choisissent un [niveau](term:shift-level)), `xkb_compat` (l’effet des modificateurs et des
touches spéciales) et `xkb_symbols` (les keysyms de chaque touche). Il est rare d’en écrire une
en entier. On choisit plutôt cinq réglages, que le guide de X.Org appelle les règles, le
modèle, la disposition, la variante et les options. Sur X11, ils se changent à tout moment avec
`setxkbmap`, par exemple `setxkbmap -layout us`.

Les dispositions elles-mêmes se trouvent dans xkeyboard-config, que freedesktop.org décrit
comme la base de données commune des configurations de clavier pour X. Chaque distribution n’a
donc pas à garder sa propre copie.

Le générateur d’Ergopti convertit son [fichier .keylayout](term:keylayout-file) de macOS en
fichiers de symboles et de types XKB. Un fichier XCompose s’y ajoute, pour des séquences du
même genre que celles de la touche [Compose](term:compose-key). C’est ensuite l’installateur
Linux de l’application Ergoptia qui les met en place. La
[page d’installation d’Ergopti](page:ergopti-installation) donne la marche à suivre.

---
type: term
slug: keymap
locale: fr
translates: '7af353ee0379'
title: Keymap
term: Keymap
aliases: [table des touches, configuration des touches, key map, key mapping]
summary: Une keymap est la table qui dit ce que fait chaque touche, soit dans le système d’exploitation, soit dans le micrologiciel du clavier.
description: Ce qu’est une keymap dans XKB, QMK et ZMK, et ce qui la distingue d’une disposition de clavier.
---

Le mot s’emploie à deux endroits, et ce glossaire utilise les deux sens.

**Dans le système.** Sur Linux, une keymap [XKB](term:xkb) est la description
complète que le système compile à partir de règles, de modèles et de
dispositions. Elle a quatre parties. La première, `xkb_keycodes`, nomme les
[keycodes](term:keycode) bruts, c’est-à-dire les codes des touches, et
`xkb_types` dit comment les modificateurs choisissent un
[niveau](term:shift-level). Ensuite, `xkb_compat` fixe l’action des
modificateurs et des touches spéciales, et `xkb_symbols` donne à chaque touche
ses [keysyms](term:keysym), les symboles qu’elle produit. Windows et macOS
parlent de « disposition de clavier » pour leurs fichiers équivalents, le
[fichier KLC](term:klc-file) et le [fichier .keylayout](term:keylayout-file).

**Dans le micrologiciel du clavier.** [QMK](term:qmk) définit une keymap comme
« un tableau de keycodes associés à une disposition physique de clavier »{en: an
array of keycodes mapped to a physical keyboard layout}. C’est un tableau en C,
avec une entrée par touche et une table par [couche](term:layer).
[ZMK](term:zmk) écrit la même chose dans un fichier devicetree `.keymap`, où une
entrée comme `&kp A` presse A. La keymap d’un micrologiciel suit le clavier
partout, et l’ordinateur ne voit que les codes qu’il envoie.

Une [disposition de clavier](term:keyboard-layout) comme le
[QWERTY](term:qwerty) ou [Ergopti](term:ergopti) est l’idée ; une keymap est un
fichier concret qui la met en œuvre.

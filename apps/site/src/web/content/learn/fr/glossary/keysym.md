---
type: term
slug: keysym
locale: fr
translates: '43879b5087b1'
title: Keysym
term: Keysym
aliases: [symbole de touche, key symbol, xkb_keysym_t]
summary: Un keysym, contraction de « key symbol », est le nombre par lequel XKB, sur Linux et d’autres systèmes de type Unix, désigne ce que produit une touche. Il représente le symbole ou la fonction dans l’état actuel du clavier.
description: Ce qu’est un keysym XKB, ce qui le distingue d’un keycode et comment une disposition de clavier Linux associe les touches aux keysyms.
---

Sur Linux, le [keycode](term:keycode) dit quelle touche a été pressée, et le
keysym ce qu’elle veut dire à ce moment-là. Une même touche peut donner
plusieurs keysyms : libxkbcommon prend l’exemple de la touche marquée A, qui
donne `a`, ou `A` avec Maj. Un keysym peut aussi représenter une fonction, comme
`Left` pour une flèche, ou une [touche morte](term:dead-key).

Dans une keymap [XKB](term:xkb), la description complète du clavier, la section
`xkb_symbols` traduit les noms de touches en keysyms, un par
[niveau](term:shift-level). La section `xkb_types` dit quels modificateurs
choisissent quel niveau.

Les keysyms sont des nombres de 32 bits qui portent un nom. Ces noms viennent du
fichier d’en-tête `xkbcommon-keysyms.h`, sans leur préfixe `XKB_KEY_`
(`XKB_KEY_a` s’écrit donc `a`). Un caractère sans nom peut s’écrire `U` suivi de
son code Unicode en hexadécimal. Les programmes convertissent un keysym en texte
avec des fonctions comme `xkb_keysym_to_utf32()`.

Windows et macOS se passent de keysyms : leurs dispositions associent
directement les caractères à un
[code de touche virtuelle](term:virtual-key-code), celui de Windows ou celui de
macOS. Le générateur d’Ergopti écrit des keysyms quand il convertit la
disposition en fichiers XKB pour Linux.

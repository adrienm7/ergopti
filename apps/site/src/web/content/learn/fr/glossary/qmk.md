---
type: term
slug: qmk
locale: fr
translates: 'a940be6ce981'
title: QMK
term: QMK
aliases: [micrologiciel QMK, QMK Firmware, Quantum Mechanical Keyboard Firmware]
summary: QMK (Quantum Mechanical Keyboard Firmware) est un micrologiciel libre qui tourne dans beaucoup de claviers personnalisés et permet d’y programmer chaque touche, chaque couche et chaque tap-hold.
description: Ce qu’est le micrologiciel QMK, comment fonctionnent ses keymaps et ses codes de touche, et ce qu’il peut ou ne peut pas changer.
---

QMK se présente comme « une communauté open source consacrée au développement de
périphériques de saisie pour ordinateur »{en: an open source community centered around developing computer input devices}.
En pratique, c’est le [micrologiciel](term:keyboard-firmware) de nombreux claviers
d’amateurs et claviers ergonomiques.

Une [keymap](term:keymap) QMK s’écrit en C. C’est un tableau par
[couche](term:layer), avec un [code de touche](term:keycode) pour chaque position.
Le glossaire de QMK définit ce code comme un nombre de 2 octets. Les codes de base,
comme `KC_A`, correspondent aux codes USB HID, et les valeurs plus élevées sont des
codes « quantum », réservés aux fonctions de QMK lui-même. Ce sont par exemple les
[touches rémanentes](term:one-shot-key), les
[combinaisons de touches](term:combo) et les touches [mod-tap](term:mod-tap). Ces
dernières donnent une touche normale sur un appui bref et un modificateur sur un
appui long. Le code tourne sur de nombreuses puces : le
guide de QMK présente les puces AVR, telles que l’atmega32u4, comme la plateforme la
plus courante, avec ChibiOS pour d’autres. QMK gère aussi les
[claviers en deux parties](term:split-keyboard), avec un contrôleur dans chaque
moitié.

Ce que QMK ne peut pas faire, c’est choisir les caractères. Il envoie des codes de
touche, et c’est toujours la [disposition de clavier](term:keyboard-layout) de
l’ordinateur qui en fait des lettres. Pour utiliser une disposition comme
[Ergopti](term:ergopti) avec un clavier QMK, on peut donc la garder installée dans
le système. QMK s’occupe alors des couches et des touches de pouce. Pour les claviers
sans fil, la principale alternative est [ZMK](term:zmk).

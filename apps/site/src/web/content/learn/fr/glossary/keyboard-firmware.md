---
type: term
slug: keyboard-firmware
locale: fr
translates: '4063764f661d'
title: Micrologiciel de clavier
term: Micrologiciel de clavier
aliases: [micrologiciel, firmware de clavier, firmware, keyboard firmware]
summary: Le micrologiciel d’un clavier est le petit programme logé dans sa puce, qui repère les touches pressées et envoie leurs codes à l’ordinateur.
description: Ce que fait le micrologiciel d’un clavier, pourquoi il envoie des codes et non des lettres, et ce qu’apportent QMK et ZMK.
---

Tous les claviers en ont un. Le glossaire de QMK le définit simplement comme
« le logiciel qui commande le MCU »{en: the software that controls your MCU},
c’est-à-dire le microcontrôleur du clavier.

Son travail principal est de parcourir la matrice. Les touches sont câblées en
rangées et en colonnes, et le micrologiciel les vérifie encore et encore, dans
une boucle sans fin. Quand une touche s’enfonce, il cherche sa position dans sa
[keymap](term:keymap), la table qui dit ce que fait chaque touche, et envoie un
code par USB ou Bluetooth.

Ce code est un nombre, et non une lettre. La documentation de QMK explique que
le clavier envoie des [scancodes](term:scancode) HID, et que c’est la
[disposition de clavier](term:keyboard-layout) du système qui décide du
caractère affiché. Un clavier réglé pour envoyer le code du Q tapera donc un A
sur un ordinateur réglé en [AZERTY](term:azerty).

La plupart des claviers sont vendus avec un micrologiciel figé. Un micrologiciel
libre comme [QMK](term:qmk) ou [ZMK](term:zmk) permet de réécrire la keymap et
d’ajouter des [couches](term:layer) ou des
[combinaisons de touches](term:combo). On peut aussi y créer des touches
[tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses.
Ces réglages sont dans le clavier et fonctionnent donc sur n’importe quel
ordinateur, sans logiciel en plus. Sur un portable, ou sur un clavier que l’on
ne peut pas reprogrammer, un logiciel comme [kanata](term:kanata) ou
l’application [Ergoptia](page:ergoptia) offre des fonctions semblables.

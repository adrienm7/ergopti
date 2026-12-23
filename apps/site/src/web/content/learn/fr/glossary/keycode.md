---
type: term
slug: keycode
locale: fr
translates: '6a786c57bb6f'
title: Keycode
term: Keycode
aliases: [code de touche, code touche clavier, key code]
summary: Un keycode, ou code de touche, est le nombre qui désigne une touche pour un programme ou un système. Il vient après la lecture du scancode, et avant qu’une disposition n’en fasse un caractère.
description: Ce qu’est un keycode (code de touche) sur Linux, XKB, macOS et QMK, et sa place entre le scancode et le caractère tapé.
---

« Keycode » est un mot courant dont le sens varie un peu d’un système à l’autre.
Dans tous les cas, il se trouve au milieu de la chaîne [scancode](term:scancode)
→ keycode → disposition → caractère.

- **Linux.** Le noyau signale les événements de touche par des codes
  `KEY_<nom>`, comme `KEY_A`, avec la valeur 1 à l’appui et 0 au relâchement.
  Les programmes les lisent avec evdev, l’interface générique du noyau pour les
  événements.
- **XKB.** Une keymap [XKB](term:xkb), la description complète du clavier, nomme
  les touches dans sa section `xkb_keycodes`. D’après libxkbcommon, ces codes
  sont en général ceux d’evdev, augmentés de 8, un décalage constant gardé pour
  des raisons historiques.
- **macOS.** Un [fichier .keylayout](term:keylayout-file) associe un résultat à
  chaque « code de touche virtuelle ». D’après la note TN2056 d’Apple, le code 0
  est celui de la touche qui tape `a` sur une disposition américaine.
- **Windows.** L’équivalent est le
  [code de touche virtuelle](term:virtual-key-code).
- **Micrologiciel de clavier.** Dans [QMK](term:qmk), un keycode est un nombre
  de 2 octets dans la configuration du clavier, comme `KC_A` ; les keycodes de
  base correspondent aux codes d’usage HID.

Un keycode ne dit pas encore quelle lettre est tapée. Seule la
[disposition de clavier](term:keyboard-layout) active en décide, selon l’état de
Maj et des autres [touches de modification](term:modifier-key).

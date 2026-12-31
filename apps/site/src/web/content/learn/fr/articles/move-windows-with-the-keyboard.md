---
type: article
slug: move-windows-with-the-keyboard
locale: fr
translates: none
title: Déplacer et ranger les fenêtres au clavier
summary: Sous Windows, la touche Windows et une flèche rangent la fenêtre d’un côté. Avec Maj en plus, elle change d’écran. Sur Mac, Fn, Contrôle et une flèche font de même depuis macOS 15, sauf pour changer d’écran. Avec GNOME, c’est Super et une flèche. Garder une fenêtre devant les autres demande un outil.
description: 'Les raccourcis clavier pour ranger une fenêtre sur une moitié d’écran, la déplacer sur un autre écran ou la garder au premier plan : Windows, Mac et Linux.'
category: input
sources:
  - title: Raccourcis clavier dans Windows
    url: https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
    publisher: Support Microsoft
    accessed: 2026-12-24
  - title: Mac window tiling icons and keyboard shortcuts
    url: https://support.apple.com/guide/mac-help/mchl9674d0b0/mac
    publisher: Assistance Apple
    accessed: 2026-12-24
  - title: Useful keyboard shortcuts
    url: https://help.gnome.org/users/gnome-help/stable/shell-keyboard-shortcuts.html.en
    publisher: Aide de GNOME
    accessed: 2026-12-24
  - title: Tile windows
    url: https://help.gnome.org/users/gnome-help/stable/shell-windows-tiled.html.en
    publisher: Aide de GNOME
    accessed: 2026-12-24
  - title: Always On Top utility for Windows
    url: https://learn.microsoft.com/en-us/windows/powertoys/always-on-top
    publisher: Microsoft Learn
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - modifier-key
  - navigation-layer
  - key-remapping
related:
  - article:what-are-keyboard-layers
  - article:different-keys-for-each-keyboard
keywords:
  - déplacer une fenêtre sur un autre écran raccourci clavier
  - raccourci clavier fenêtre
  - garder une fenêtre au premier plan
  - fenêtres côte à côte raccourci
pages:
  - ergoptia-features
---

Attraper une fenêtre par sa barre de titre demande de viser. Au clavier, un seul geste suffit, mais chaque système a le sien.

## Quelles touches rangent une fenêtre ?

| Pour                       | Windows 11                              | macOS 15 et après      | GNOME                |
| -------------------------- | --------------------------------------- | ---------------------- | -------------------- |
| La moitié gauche ou droite | Windows + ← ou →                        | Fn + Contrôle + ← ou → | Super + ← ou →       |
| La moitié haute ou basse   | Windows + Alt + ↑ ou ↓                  | Fn + Contrôle + ↑ ou ↓ | rien par défaut      |
| Tout l’écran               | Windows + ↑                             | Fn + Contrôle + F      | Super + ↑            |
| L’écran d’à côté           | Windows + Maj + ← ou →                  | rien par défaut        | Super + Maj + ← ou → |
| Un quart de l’écran        | Windows + ← ou →, puis Windows + ↑ ou ↓ | menu Fenêtre           | rien par défaut      |

Sous Windows, les flèches s’additionnent. Windows + ↑ agrandit la fenêtre à tout l’écran, et un second appui la réduit à la
moitié haute. Après
Windows + ←, le même Windows + ↑ donne le quart en haut à gauche. Nous avons essayé ces touches sous Windows 11.

## Pourquoi le raccourci ne fait-il rien ?

- **Sur un Mac avec un clavier d’une autre marque**, la touche Fn peut manquer, ou ne jamais atteindre l’ordinateur. Les mêmes
  commandes se trouvent dans le menu **Fenêtre > Déplacer et redimensionner**.
- **Sur un Mac plus ancien**, avant macOS 15, ces raccourcis n’existent pas.
- **Avec un seul écran**, les touches qui changent d’écran n’ont nulle part où aller.

## Comment garder une fenêtre au premier plan ?

Windows n’a pas de raccourci pour cela. PowerToys, un ensemble d’outils gratuits de Microsoft, en ajoute un : Windows + Ctrl + T,
et les mêmes touches pour revenir en arrière. Sur Mac, seule l’application elle-même peut décider de rester devant. Avec GNOME, le menu
de la fenêtre propose **Toujours au premier plan**.

## Peut-on choisir ses propres touches ?

Oui, avec un outil qui attribue une action à une touche. [Ergoptia](page:ergoptia-features) range une fenêtre sur une moitié ou un quart de l’écran, la centre, la réduit ou l’envoie sur l’écran d’à côté. Une
touche, un raccourci ou un geste du pavé tactile peut déclencher chacune de ces actions. Sous Linux, la plupart demandent une session X11. Une [couche](article:what-are-keyboard-layers) leur convient bien :
les flèches y déplacent le curseur, et une touche de plus leur fait déplacer la fenêtre.

## Lesquels retenir en premier ?

Deux suffisent pour commencer : la moitié d’écran et l’écran d’à côté. Ce sont ceux qui servent le plus souvent. Le
troisième attendra le moment où la main repart vers la souris.

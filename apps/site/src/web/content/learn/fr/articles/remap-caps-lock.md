---
type: article
slug: remap-caps-lock
locale: fr
translates: none
title: Transformer Verr. Maj en Ctrl, en Échap, ou les deux à la fois
summary: Sur Mac, un menu des réglages du clavier suffit. Sous Linux, c’est une option de la disposition. Sous Windows, PowerToys, un outil gratuit de Microsoft, s’en charge. Pour obtenir deux touches en une, Échap sur un appui bref et Ctrl sur un appui long, il faut un outil comme kanata, Karabiner-Elements ou Ergoptia.
description: 'Donner à Verr. Maj le rôle de Ctrl, d’Échap, de Retour arrière ou de deux touches à la fois : les étapes sous Windows 11, sur Mac et sous Linux.'
category: input
sources:
  - title: Keyboard Manager utility for Windows
    url: https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager
    publisher: Microsoft Learn
    accessed: 2026-12-24
  - title: Change the behavior of the modifier keys on Mac
    url: https://support.apple.com/guide/mac-help/change-the-behavior-of-the-modifier-keys-mchlp1011/mac
    publisher: Assistance Apple
    accessed: 2026-12-24
  - title: xkeyboard-config(7)
    url: https://man.archlinux.org/man/xkeyboard-config.7.en
    publisher: Pages de manuel d’Arch Linux
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - modifier-key
  - kanata
  - karabiner-elements
related:
  - article:caps-lock-or-shift
  - article:what-are-home-row-mods
  - article:how-to-import-key-remaps
keywords:
  - remplacer verr maj par ctrl
  - désactiver verr maj windows 11
  - changer la touche verr maj
  - verr maj échap
pages:
  - ergoptia
  - ergoptia-features
---

Verr. Maj occupe l’une des meilleures places du clavier, juste à côté du Q, pour un rôle que presque personne n’utilise. Voici
comment lui en donner un autre.

## Quel nouveau rôle choisir ?

| Choix                       | Pour qui                                                                                             |
| --------------------------- | ---------------------------------------------------------------------------------------------------- |
| **Ctrl** (Commande sur Mac) | qui copie, colle et enregistre toute la journée                                                      |
| **Échap**                   | qui utilise Vim, ou ferme sans cesse des menus                                                       |
| **Retour arrière**          | qui écrit beaucoup : c’est [l’une des touches les plus tapées](article:most-used-keys-on-a-keyboard) |
| **Deux touches en une**     | qui veut Ctrl sur un appui long, et Échap ou Entrée sur un appui bref                                |

En cas d’hésitation, Ctrl est un bon début : il sert dans tous les logiciels, et la différence se sent dès le premier jour.

## Comment faire sous Windows ?

1. Installer **PowerToys**, de Microsoft, puis l’ouvrir.
2. Choisir **Keyboard Manager**, qui garde son nom anglais, puis l’activer.
3. Cliquer sur **Ouvrir l’éditeur**, puis sur **Nouveau** : Verr. Maj est la touche à changer, et Ctrl gauche la touche à
   envoyer.
4. Enregistrer. Le changement est immédiat, et dure tant que PowerToys est ouvert. Nous l’avons essayé sous Windows 11.

Microsoft signale deux limites. Le changement n’atteint pas un logiciel lancé en administrateur, sauf si PowerToys l’est aussi. Et
l’outil est déconseillé pendant les jeux.

## Comment faire sur un Mac ?

1. Ouvrir **Réglages Système > Clavier**.
2. Cliquer sur **Raccourcis clavier**, puis sur **Touches de modification**.
3. En face de Verrouillage Majuscule, choisir la touche voulue, par exemple Contrôle, Commande ou Échap.

Rien n’est à installer. La liste ne contient que les touches de modification et Échap : pour Retour arrière, il faut un autre outil.

## Comment faire sous Linux ?

Les dispositions y ont des options toutes prêtes :

- `ctrl:nocaps` fait de Verr. Maj une touche Ctrl ;
- `caps:escape` en fait une touche Échap ;
- `caps:backspace` en fait un Retour arrière ;
- `caps:digits_row` lui fait écrire les chiffres de la rangée du haut, ce qui vise justement l’AZERTY.

Avec KDE, elles se cochent dans les options avancées du clavier. Avec GNOME, elles se trouvent dans l’application Ajustements.

## Comment réunir Échap et Ctrl sur la même touche ?

Avec un outil qui distingue [l’appui bref de l’appui long](term:tap-hold).

- [Karabiner-Elements](term:karabiner-elements) sur Mac, et [kanata](term:kanata) sur les trois systèmes, le font en quelques lignes de réglage.
- [Ergoptia](page:ergoptia-features) l’a déjà : dès l’installation, Verr. Maj donne Entrée sur un appui bref et Ctrl sur un appui long (Commande sur
  Mac). Le menu sert à choisir d’autres touches.

## Et pour écrire en capitales ?

Pour une lettre, la touche Maj suffit. Pour un mot entier, [d’autres moyens existent](article:caps-lock-or-shift), qui s’arrêtent seuls à la fin du
mot.

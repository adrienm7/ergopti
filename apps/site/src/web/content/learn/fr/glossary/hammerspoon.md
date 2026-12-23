---
type: term
slug: hammerspoon
locale: fr
translates: '8744d407c3c5'
title: Hammerspoon
term: Hammerspoon
aliases: [Hammerspoon 2, hs, automatisation macOS]
summary: Hammerspoon est un outil gratuit d’automatisation pour macOS, qui relie les fonctions du système, y compris les événements du clavier, à des scripts écrits par l’utilisateur.
description: Ce qu’est Hammerspoon, comment il intercepte et envoie des frappes sur macOS et ce que l’application Ergoptia en fait.
---

Hammerspoon est avant tout un pont. Ses modules ouvrent des morceaux de macOS,
comme les fenêtres, le presse-papiers ou le clavier, à un langage de script. Le
Hammerspoon d’origine, appelé désormais Hammerspoon 1, exécute des scripts Lua à
partir de `~/.hammerspoon/init.lua`. Son site présente aussi Hammerspoon 2, une
réécriture qui se programme en JavaScript. À la dernière relecture de cette
page, il était encore en bêta et demandait macOS 27 ou une version plus récente.
Le site assure que Hammerspoon 1 « ne va pas disparaître »{en: isn't going
anywhere}.

Pour la frappe, le module important est `hs.eventtap`. D’après sa documentation,
il peut « se brancher sur les événements d’entrée (souris, clavier, pavé
tactile) pour les observer et éventuellement les remplacer »{en: tap into input
events (mouse, keyboard, trackpad) for observation and possibly overriding
them}. Il peut aussi envoyer des événements de clavier. Avec lui, un script peut
créer des [hotstrings](term:hotstring), des [couches](term:layer) ou des touches
[tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses.

Le pilote macOS de l’application Ergoptia est écrit en Lua pour Hammerspoon, et
joue le même rôle que le pilote [AutoHotkey](term:autohotkey) sur Windows. Les
lettres, elles, viennent toujours du [fichier .keylayout](term:keylayout-file)
installé. La [page d’Ergoptia](page:ergoptia) présente l’application.

Pour remapper des touches sans écrire de code, beaucoup d’utilisateurs de Mac
préfèrent [Karabiner-Elements](term:karabiner-elements).

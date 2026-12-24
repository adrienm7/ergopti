---
type: term
slug: ukelele
locale: fr
translates: 'f1d957b5bc6c'
title: Ukelele
term: Ukelele
aliases:
  [
    éditeur de disposition de clavier pour Mac,
    Ukelele keyboard layout editor,
    Unicode Keyboard Layout Editor
  ]
summary: Ukelele est un programme gratuit de SIL pour macOS qui crée et modifie des dispositions de clavier, en faisant glisser les caractères sur un dessin des touches.
description: Ce que fait Ukelele, l’éditeur de dispositions de clavier pour macOS, et son lien avec les fichiers .keylayout.
---

Le nom est un jeu de mots sur « Unicode Keyboard Layout Editor ». Le programme a été écrit
par John Brownie et est distribué par SIL Global, sous une licence gratuite
(<span lang="en">freeware</span>). SIL annonce que les futures versions seront libres. La
version 3.7.2, datée du 1er décembre 2026, demande macOS 12 ou plus récent.

Ukelele modifie les [fichiers .keylayout](term:keylayout-file), le format XML qu’Apple
décrit dans sa note TN2056. Écrire ce XML à la main est long. Chaque touche demande un code
de touche virtuelle, et les [touches mortes](term:dead-key) forment une petite machine à
états, avec des actions et des états. Ukelele cache tout cela, car il suffit de
glisser-déposer les caractères sur les touches. Le résultat s’installe comme n’importe quel
fichier `.keylayout`, dans le dossier `Keyboard Layouts` d’un dossier Bibliothèque.

Il joue sur macOS le même rôle que [MSKLC](term:msklc) sur Windows. Comme lui, il ne change
que ce que tapent les touches. Pour les touches [tap-hold](term:tap-hold), où un appui bref
et un appui long font deux choses, et pour les [hotstrings](term:hotstring), il faut un autre
programme, comme [Hammerspoon](term:hammerspoon) ou
[Karabiner-Elements](term:karabiner-elements).

---
type: article
slug: how-to-move-from-kanata
locale: fr
translates: 'a4ecf5b0ccb0'
title: Faut-il passer de Kanata à Ergoptia ?
summary: Souvent, non. Kanata change n’importe quelle touche, avec autant de couches que l’on veut. Ergoptia règle les touches autour des lettres, met des modificateurs sur la rangée de repos et a une couche de navigation. Elle suffit quand Kanata sert pour Verr. Maj, Espace, les pouces ou la rangée de repos.
description: 'Kanata ou Ergoptia : ce qu’Ergoptia peut reprendre d’un fichier .kbd, ce qu’elle ne peut pas reprendre, et à qui Kanata convient mieux.'
keywords:
  - alternative à kanata
  - kanata sans fichier de configuration
  - importer un fichier kbd kanata
---

Kanata et Ergoptia changent tous deux ce que fait une touche, sur Windows, macOS et
Linux {{data:platforms.ergoptia.linux.badge}}. Ils ne vont pas aussi loin l’un que
l’autre : mieux vaut donc savoir ce que l’on perdrait avant de changer.

## Quelle partie d’un fichier Ergoptia peut-elle reprendre ?

Le fichier `.kbd` se dépose dans la fenêtre d’import. Ergoptia lit sa première couche et
donne les réglages à copier pour :

- les [tap-holds](term:tap-hold), ces touches dont un appui bref et un appui long font
  deux choses, sur les touches qu’elle connaît, comme Verr. Maj, Espace, Entrée et les
  modificateurs ;
- une touche qui, maintenue, donne un ou plusieurs modificateurs, ou la couche de
  navigation ;
- les changements simples, comme Verr. Maj qui devient Échap.

Rien n’est modifié automatiquement. Le rapport est décrit dans
[l’article sur l’import des remappages](article:how-to-import-key-remaps).

Les [modificateurs sur les lettres](article:what-are-home-row-mods) n’y figurent pas. Ils
ont leur propre fenêtre, dans le menu Tap-Holds, et restent éteints tant qu’on ne les
active pas. L’ordre s’y choisit et s’y essaie, comme la main qui tape chaque touche.

## Que perdrait-on ?

- Des délais propres à chaque lettre. Dans Ergoptia, les lettres de la rangée de repos ont
  toutes les mêmes.
- Des lettres qui font autre chose. Pour tous les claviers à la fois, une lettre ne peut
  que devenir un modificateur. Sur macOS et Linux, toutes les touches d’un clavier choisi
  peuvent changer.
- Les [couches](article:what-are-keyboard-layers) autres que la navigation.
- Les macros, et les touches pressées ensemble pour faire autre chose.

## Qui devrait garder Kanata ?

Toute personne qui a pris l’habitude d’une de ces fonctions. Pour les seuls modificateurs
sur les lettres, les deux font l’essentiel : par défaut, une lettre maintenue
n’agit que sur les touches de l’autre main.

## À qui Ergoptia conviendrait-elle mieux ?

Aux personnes qui se servent de Kanata pour les pouces ou la rangée de repos, et préfèrent
un menu à un fichier. S’y ajoutent les abréviations et les
corrections, dans la même application.

## Les deux peuvent-ils tourner ensemble ?

Nous ne l’avons pas essayé. Deux programmes qui lisent les mêmes touches peuvent se gêner.
Pour un essai, le plus simple est de couper les tap-holds d’Ergoptia et de garder ses
[hotstrings](term:hotstring).

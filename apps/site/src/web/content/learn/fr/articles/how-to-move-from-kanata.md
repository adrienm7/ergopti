---
type: article
slug: how-to-move-from-kanata
locale: fr
translates: '25e356fe6426'
title: Faut-il passer de Kanata à Ergoptia ?
summary: Souvent, non. Kanata change n’importe quelle touche, avec autant de couches que l’on veut. Ergoptia règle les touches autour des lettres et une couche de navigation. Sur macOS et Linux, elle règle aussi toutes les touches d’un clavier choisi. Elle suffit quand Kanata sert pour Verr. Maj, Espace ou les pouces.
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

## Que perdrait-on ?

- Les [modificateurs sur les lettres](article:what-are-home-row-mods), tels qu’on peut
  s’en servir à pleine vitesse. Sur macOS et Linux, une lettre peut devenir un modificateur sur un
  clavier choisi, mais sans règle pour chaque main. Sur Windows, aucune lettre ne peut
  changer.
- Les [couches](article:what-are-keyboard-layers) autres que la navigation.
- Les macros, et les touches pressées ensemble pour faire autre chose.

## Qui devrait garder Kanata ?

Toute personne qui a pris l’habitude d’une de ces fonctions. Kanata a des règles pour
distinguer les deux mains, ce qui rend les modificateurs sur les lettres utilisables, et
Ergoptia n’a rien de tel.

## À qui Ergoptia conviendrait-elle mieux ?

Aux personnes qui se servent de Kanata pour quelques touches de pouce et préfèrent les
régler dans un menu plutôt que dans un fichier. S’y ajoutent les abréviations et les
corrections, dans la même application.

## Les deux peuvent-ils tourner ensemble ?

Nous ne l’avons pas essayé. Deux programmes qui lisent les mêmes touches peuvent se gêner.
Pour un essai, le plus simple est de couper les tap-holds d’Ergoptia et de garder ses
[hotstrings](term:hotstring).

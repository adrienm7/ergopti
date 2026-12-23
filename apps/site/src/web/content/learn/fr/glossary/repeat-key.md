---
type: term
slug: repeat-key
locale: fr
translates: '80e912e7d819'
title: Touche de répétition
term: Touche de répétition
aliases: [touche répéter, touche de doublement, repeat key, QK_REPEAT_KEY, QK_REP]
summary: Une touche de répétition tape à nouveau le dernier caractère ou la dernière touche. Une lettre double, comme le ss de « passer », ne demande alors plus deux appuis du même doigt.
description: Ce qu’est une touche de répétition, pourquoi elle évite les lettres doubles sur un seul doigt, et comment QMK, ZMK, kanata et Ergopti la proposent.
---

Taper une lettre double, c’est presser deux fois la même touche avec le même doigt :
une [répétition d’une même touche](term:same-key-repeat). Une touche de répétition
partage ce travail entre deux doigts : l’un tape la lettre, puis un autre, souvent
un pouce, presse la touche de répétition.

La documentation de QMK prend l’exemple du mot anglais
<span lang="en">dazzle</span>. Le double appui sur Z « peut devenir un roulement de
Z vers Repeat, ce qui est potentiellement plus rapide et plus
confortable »{en: can instead be a roll from Z to Repeat, which is potentially faster and more comfortable}.
La touche Repeat de QMK retient aussi les modificateurs, et peut donc répéter un
raccourci comme Ctrl+Maj+Flèche droite. Sa compagne, Alternate Repeat, fait le
contraire de la dernière touche (Gauche après Droite). Elle peut aussi être réglée
pour taper n’importe quoi après une touche donnée, ce qui est la base de la
[touche magique](term:magic-key). ZMK a `&key_repeat`, et
[kanata](term:kanata) a également une action de répétition.

Avec la disposition [Ergopti](page:ergopti), c’est la touche ★ qui joue ce rôle, par
logiciel, grâce à [Ergoptia](page:ergoptia-hotstrings) : quand aucune abréviation
n’attend d’être développée, ★ double la lettre précédente. Ergoptia sait aussi
émuler la touche de répétition d’une autre disposition sur Windows, macOS et Linux
{{data:platforms.ergoptia.linux.badge}}. Aucun fichier de disposition natif (KLC,
`.keylayout`, XKB) ne peut en effet en décrire une.

En contrepartie, il faut lui réserver une touche libre et facile d’accès, en général
sous un pouce, et prendre une nouvelle habitude.

::demo{name="repeat-key-demo"}

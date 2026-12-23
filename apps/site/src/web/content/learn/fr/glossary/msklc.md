---
type: term
slug: msklc
locale: fr
translates: '8419c24e6861'
title: MSKLC
term: Microsoft Keyboard Layout Creator
aliases: [MSKLC, créateur de disposition de clavier Microsoft, Keyboard Layout Creator]
summary: Microsoft Keyboard Layout Creator, ou MSKLC, est un programme gratuit de Microsoft pour Windows. Il sert à créer ou à modifier des dispositions de clavier et à en faire un paquet d’installation.
description: Ce que fait Microsoft Keyboard Layout Creator, ce qu’il produit, et ce qu’il ne sait pas faire.
---

Avec MSKLC, on choisit sans écrire de code les caractères que donne chaque touche,
avec ou sans Maj et [AltGr](term:altgr), et l’on définit des
[touches mortes](term:dead-key). La page de téléchargement de Microsoft cite
quatre usages. On peut concevoir une disposition à partir de rien, partir d’une
disposition existante, modifier un fichier `.KLC` existant, ou préparer des
dispositions pour les déployer et les installer. La version proposée aujourd’hui
est la 1.4, publiée le 15 juillet 2024. La liste des dispositions de clavier de
Windows, chez Microsoft, renvoie au même téléchargement.

Son fichier de travail est le [fichier KLC](term:klc-file). C’est le paquet qu’il
fabrique qui permet à d’autres d’installer la disposition sur leur propre
ordinateur Windows.

MSKLC ne change que ce que tape chaque touche. Il n’ajoute ni touches
[tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses, ni
[couches](term:layer) au-delà des niveaux habituels, ni
[hotstrings](term:hotstring). C’est le travail d’outils comme
[AutoHotkey](term:autohotkey) ou [kanata](term:kanata), qui doivent tourner en
permanence. Sur macOS, [Ukelele](term:ukelele) joue un rôle comparable pour les
[fichiers .keylayout](term:keylayout-file).

Ergopti ne dépend pas de MSKLC pour créer ses fichiers Windows : son propre
générateur écrit la source KLC et les DLL de clavier.

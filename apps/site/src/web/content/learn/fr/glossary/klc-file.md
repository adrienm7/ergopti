---
type: term
slug: klc-file
locale: fr
translates: '6a794ef67a82'
title: Fichier KLC
term: Fichier KLC
aliases: [.klc, fichier source MSKLC, Keyboard Layout Creator, KLC file]
summary: Un fichier KLC est le fichier source d’une disposition de clavier Windows, que Microsoft Keyboard Layout Creator lit, modifie et transforme en disposition à installer.
description: Ce que contient un fichier .klc, ce que MSKLC en fait et comment le générateur d’Ergopti en écrit un pour Windows.
---

Sur Windows, une [disposition de clavier](term:keyboard-layout) s’installe sous
la forme d’un fichier compilé, et le fichier KLC en est la source lisible.
D’après la page de téléchargement de [MSKLC](term:msklc), chez Microsoft,
l’outil peut créer une disposition de zéro ou à partir d’une autre. Il sait
aussi modifier un fichier `.KLC` existant et empaqueter le résultat pour
l’installation.

Pour chaque touche, un fichier KLC réunit les trois informations dont Windows a
besoin. Les deux premières sont le [scancode](term:scancode) de son emplacement
physique et le [code de touche virtuelle](term:virtual-key-code) que la
disposition lui donne. La troisième, ce sont les caractères qu’elle tape à
chaque [niveau](term:shift-level) (seule, avec Maj, avec [AltGr](term:altgr),
etc.). Le fichier énumère aussi les [touches mortes](term:dead-key) et les
caractères qu’elles composent.

Dans le dépôt d’Ergopti, le fichier KLC n’est pas écrit à la main. Le générateur
(`packages/layout/generator`) convertit la disposition en un fichier KLC et en
sources de DLL de clavier. Un autre outil construit ensuite les fichiers x86,
x64, ARM64 et WOW64 et leur installateur, sur n’importe quel système. Le
résultat s’installe depuis la
[page d’installation d’Ergopti](page:ergopti-installation).

Ses équivalents sur macOS et Linux sont le
[fichier .keylayout](term:keylayout-file) et le fichier de symboles
[XKB](term:xkb).

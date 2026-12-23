---
type: term
slug: altgr
locale: fr
translates: 'bfeb6cd82c65'
title: AltGr
term: AltGr
aliases: [touche AltGr, Alt Gr, Alt droite, AltGraph, Alternate Graphic, ISO Level 3 Shift]
summary: AltGr est une touche de modification, en général à droite de la barre d’espace. Quand on la maintient, les mêmes touches tapent un troisième jeu de caractères, comme € ou @.
description: À quoi sert la touche AltGr sur Windows, macOS et Linux, pourquoi Windows confond Ctrl+Alt et AltGr, et ce que les dispositions en font.
---

AltGr est l’abréviation de <span lang="en">Alternate Graphic</span>. Là où un
clavier américain a une touche Alt à droite, la plupart des dispositions
européennes ont AltGr. Maintenir cette touche donne accès au troisième
[niveau](term:shift-level) de chaque touche, et AltGr avec Maj au quatrième. Sur
la disposition française [AZERTY](term:azerty), AltGr+E donne `€`.

Chaque système s’y prend un peu différemment :

- **Windows** traduit AltGr par Ctrl gauche et Alt droite ; c’est pour cela que
  la documentation d’AutoHotkey l’écrit `<^>!`. Il prend aussi Ctrl+Alt pour
  AltGr, ce qui explique pourquoi certains raccourcis en Ctrl+Alt entrent en
  conflit avec des caractères sur les dispositions européennes.
- **Linux** ([XKB](term:xkb)) l’appelle `ISO_Level3_Shift`. Dans la
  documentation de xkbcommon, le niveau 3 est « AltGr » et le niveau 4 « Maj +
  AltGr ».
- **macOS** n’a pas d’AltGr, mais la touche Option joue le même rôle : elle
  donne des caractères supplémentaires et des [touches mortes](term:dead-key),
  comme Option-N pour un tilde.

Des dispositions comme [Ergopti](term:ergopti) et le [bépo](term:bepo) placent
beaucoup de symboles et d’accents sous AltGr, qui devient ainsi une
[couche de symboles](term:symbol-layer) que tous les systèmes connaissent déjà.

::demo{name="altgr-layer-demo"}

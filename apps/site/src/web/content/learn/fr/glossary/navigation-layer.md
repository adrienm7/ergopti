---
type: term
slug: navigation-layer
locale: fr
translates: '00e2bcc1694e'
title: Couche de navigation
term: Couche de navigation
aliases: [couche des flèches, navigation layer, nav layer, couche Extend]
summary: Une couche de navigation est une couche qui, tant qu’elle est maintenue, place sous les doigts les flèches, Début, Fin, Page précédente, Page suivante et des commandes d’édition.
description: Ce qu’est une couche de navigation, pourquoi elle évite d’aller chercher les flèches, et comment les micrologiciels et Ergoptia en proposent une.
---

Sur un clavier ordinaire, les flèches, Début et Fin sont loin de la
[rangée de repos](term:home-row) : pour corriger un texte, la main doit faire
l’aller-retour. Une couche de navigation amène ces touches sous les doigts.
Pendant qu’une touche est maintenue, I, J, K et L (en QWERTY) deviennent par
exemple Haut, Gauche, Bas et Droite. D’autres touches peuvent devenir Début, Fin,
Page précédente, Page suivante, Retour arrière, Suppr ou des raccourcis comme
« mot précédent ».

Les flèches s’emploient souvent avec une
[touche de modification](term:modifier-key) comme Maj ou Ctrl. Beaucoup de couches
de navigation gardent donc les modificateurs sur l’autre main, pour que Maj et une
flèche sélectionnent toujours du texte.

Dans un micrologiciel comme [QMK](term:qmk) ou [ZMK](term:zmk), c’est une
[couche](term:layer) comme une autre, souvent placée sur une touche de pouce
[layer-tap](term:layer-tap). Cette touche active la couche quand on la maintient
et tape une touche normale sur un appui bref. Dans la communauté Colemak, elle est
couramment appelée la couche « Extend ».

[Ergoptia](page:ergoptia-features) en ajoute une par logiciel sur Windows, macOS et
Linux {{data:platforms.ergoptia.linux.badge}}. Par défaut, sur Windows et Linux,
maintenir la touche Alt gauche transforme les lettres en actions de navigation (flèches,
déplacements par mot et par ligne, gestion des fenêtres, volume). Un appui bref sur
cette même touche donne Retour arrière. Les touches de la couche sont des données
modifiables, pas du code figé.

::demo{name="layer-switcher"}

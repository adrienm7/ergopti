---
type: term
slug: home-row-mods
locale: fr
translates: '9abf8a181345'
title: Modificateurs sur la rangée de repos (home-row mods)
term: Modificateurs sur la rangée de repos
aliases: [home-row mods, home row mods, HRM, modificateurs sur la rangée du milieu]
summary: Les modificateurs sur la rangée de repos (home-row mods) sont des touches qui tapent leur lettre sur un appui bref. Quand on les maintient, elles font office de Maj, Ctrl, Alt ou de touche système.
description: Ce que sont les home-row mods, pourquoi on les utilise, pourquoi ils se déclenchent à tort et les réglages de QMK et ZMK pour les maîtriser.
---

Avec les modificateurs sur la rangée de repos, les doigts ne quittent jamais la
[rangée de repos](term:home-row) pour atteindre Ctrl ou Maj. En QWERTY, un ordre
courant donne à A, S, D, F les rôles de GUI (la touche système), Alt, Ctrl et
Maj. La main droite les retrouve en miroir sur J, K, L et `;`. Pour obtenir
Maj+J, il suffit de maintenir F et de presser J de l’autre main.

La documentation de QMK résume bien le compromis. Ces touches réduisent les
mouvements des mains et peuvent améliorer le confort, mais elles servent aussi à
taper vite. Elles activent donc parfois un modificateur par accident quand les
frappes se chevauchent, ou écrivent une lettre alors que l’on voulait le
modificateur. QMK conclut qu’« il n’existe pas de configuration unique et
parfaite pour les home-row mods »{en: there is no single perfect configuration
for home row mods}.

Les outils proposent plusieurs remèdes :

- Un [délai d’appui](term:tapping-term), la durée qui sépare l’appui bref de
  l’appui long, plus long pour ces seules touches.
- [Permissive Hold](term:permissive-hold), ou le mode « balanced » de ZMK.
- **Les mains opposées** : le Chordal Hold de QMK et le hold-tap positionnel de
  ZMK (`hold-trigger-key-positions`) n’acceptent l’appui long qu’avec une touche
  de l’autre main.
- **Le temps d’inactivité** : le Flow Tap de QMK et `require-prior-idle-ms` de
  ZMK comptent comme un appui bref toute touche pressée en pleine frappe rapide.

ZMK documente un réglage dit « timeless », qui les combine, et les deux projets
rappellent que les bonnes valeurs dépendent de la frappe de chacun.

Ces modificateurs viennent surtout d’un micrologiciel ([QMK](term:qmk),
[ZMK](term:zmk)) ou d’une configuration [kanata](term:kanata).
[Ergoptia](page:ergoptia-features) les ajoute à n’importe quel clavier, sur Windows, macOS et
Linux {{data:platforms.ergoptia.linux.badge}} ; ils sont désactivés par défaut. Les [Callum mods](term:callum-mods) placent les mêmes modificateurs sur une couche, et aucune lettre
n’attend plus.

::demo{name="home-row-mods-demo"}

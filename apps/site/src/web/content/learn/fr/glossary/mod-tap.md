---
type: term
slug: mod-tap
locale: fr
translates: 'a53ff6d2237b'
title: Mod-tap
term: Mod-tap
aliases: [touche mod-tap, modifier-tap, MT]
summary: Une touche mod-tap est une touche tap-hold qui tape une touche normale quand l’appui est bref. Maintenue, elle sert de modificateur, comme Maj, Ctrl, Alt ou la touche du système.
description: Ce qu’est une touche mod-tap, comment QMK, ZMK et kanata l’écrivent, et sur quelles touches on la place.
---

Le mod-tap est la forme la plus courante de touche [tap-hold](term:tap-hold),
c’est-à-dire de touche où un appui bref et un appui long font deux choses. Ici,
l’appui long donne une [touche de modification](term:modifier-key). La
documentation de QMK prend l’exemple d’une touche qui envoie Échap sur un appui
bref et joue le rôle de Ctrl ou de Maj tant qu’elle est maintenue.

Voici comment les principaux outils l’écrivent :

| Outil  | Syntaxe                     | Effet                              |
| ------ | --------------------------- | ---------------------------------- |
| QMK    | `MT(MOD_LCTL, KC_ESC)`      | Ctrl en appui long, Échap en bref  |
| QMK    | `LSFT_T(KC_A)`              | Maj en appui long, A en appui bref |
| ZMK    | `&mt LEFT_SHIFT A`          | Maj en appui long, A en appui bref |
| kanata | `(tap-hold 200 200 a lsft)` | Maj en appui long, A en appui bref |

Une même touche peut réunir plusieurs modificateurs : avec
`MT(MOD_LCTL | MOD_LSFT, KC_ESC)`, QMK maintient Ctrl et Maj ensemble.

Par défaut, le mod-tap de ZMK préfère l’appui long : presser une autre touche
pendant qu’il est enfoncé suffit à en faire un modificateur. QMK, lui, attend
normalement la fin du [délai d’appui](term:tapping-term), et des options comme
[Permissive Hold](term:permissive-hold) lui font prendre sa décision plus tôt.

On place surtout les mod-taps sur des touches que l’on maintient rarement en
tapant : Verr. Maj, Échap, Espace, Entrée ou les touches de pouce. Sur les lettres,
ils deviennent des
[modificateurs sur la rangée de repos](term:home-row-mods) (home-row mods), plus
délicats à régler parce que les lettres s’enchaînent en roulements rapides.
[Ergoptia](page:ergoptia-features) crée des mod-taps par logiciel sur les
modificateurs et les touches du bord, par exemple une touche Verr. Maj qui
maintient Ctrl.

::demo{name="tap-hold-timeline"}

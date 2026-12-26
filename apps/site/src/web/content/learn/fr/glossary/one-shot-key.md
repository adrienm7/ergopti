---
type: term
slug: one-shot-key
locale: fr
translates: 'fa3f7fabd7ab'
title: Touche rémanente
term: Touche rémanente
aliases: [Maj rémanente, modificateur rémanent, touche collante, one-shot key, sticky key, OSM, OSL]
summary: Une touche rémanente est une touche de modification ou de couche que l’on presse une fois et qui s’applique à la touche suivante, et à elle seule. Il n’y a donc jamais besoin de la maintenir.
description: Ce que sont les touches rémanentes, comment QMK, ZMK et Ergoptia les réalisent, et ce qui les distingue du réglage d’accessibilité voisin.
---

Maintenir Maj en tapant une lettre est un petit étirement, répété des milliers de
fois par jour. Une touche Maj rémanente l’évite : presser Maj, la relâcher, puis
presser `a` donne `A`. La touche d’après est de nouveau en minuscule.

Dans QMK, les modificateurs rémanents (`OSM(MOD_LSFT)`) et les couches rémanentes
(`OSL(layer)`) restent actifs jusqu’à la touche suivante. Maintenus, ils se
comportent comme des modificateurs normaux. Cinq appuis brefs de suite
verrouillent le modificateur, et un délai peut le relâcher. ZMK a la même idée sous
le nom de <span lang="en">sticky key</span> (`&sk LSHIFT`) : par défaut, la touche
attend la suivante pendant une seconde, durée réglée par `release-after-ms`. Sur
Linux, XKB dit que le modificateur est « latched », c’est-à-dire actif d’un appui
jusqu’à la prochaine touche qui n’est pas un modificateur.

Les systèmes ont un réglage d’accessibilité proche, appelé « Touches à auto-maintien »
sur Mac (<span lang="en">Sticky Keys</span> en anglais). Grâce à lui, les touches d’un
raccourci se pressent l’une après l’autre au lieu d’être maintenues ensemble.

[Ergoptia](page:ergoptia-features) a une touche Maj rémanente sur Windows, macOS et
Linux {{data:platforms.ergoptia.linux.badge}}. Par défaut, sur Windows et Linux, c’est
l’appui bref sur Ctrl droit. Elle met le caractère suivant en majuscule et donne un
résultat particulier avec certains signes de ponctuation : suivie d’une virgule, elle
tape « ; » précédé d’une espace. Si aucune touche ne suit, elle s’annule après un court
délai. Pour des mots entiers, il existe aussi [Caps Word](term:caps-word).

::demo{name="one-shot-demo"}

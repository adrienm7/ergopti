---
type: term
slug: zmk
locale: fr
translates: '50f72517eae7'
title: ZMK
term: ZMK
aliases: [micrologiciel ZMK, ZMK Firmware]
summary: ZMK est un micrologiciel de clavier libre, bâti sur le système d’exploitation temps réel Zephyr et conçu pour les claviers filaires et surtout pour les claviers sans fil Bluetooth.
description: Ce qu’est le micrologiciel ZMK, comment fonctionnent ses keymaps et ses comportements, et comment il gère les claviers sans fil en deux parties.
---

La documentation de ZMK le présente comme « un micrologiciel de clavier open source (MIT) bâti
sur le système d’exploitation temps réel du projet Zephyr »{en: an open source (MIT) keyboard firmware built on the Zephyr Project Real Time Operating System}.
Son point fort est le Bluetooth Low Energy : la liste de ses fonctions cite une faible latence
et l’appairage avec plusieurs appareils.

Une [keymap](term:keymap) ZMK est un fichier devicetree nommé `<keyboard>.keymap`. Chaque
[couche](term:layer) y est une liste d’associations, une par touche, et chaque association
appelle un « comportement »{en: behaviour}. Ainsi, `&kp A` presse A, et `&mt LSHIFT D` est une
touche [mod-tap](term:mod-tap), qui tape D sur un appui bref et joue le rôle de Maj quand elle est
maintenue.

Dans un [clavier en deux parties](term:split-keyboard), une moitié est la « centrale » et les
autres sont les « périphériques ». Ces dernières envoient la position des touches à la
centrale, qui exécute la keymap et parle à l’ordinateur. Par convention, la centrale est la
moitié gauche. La documentation de ZMK précise que les claviers en deux parties sans fil sont
pris en charge. La liaison filaire entre les moitiés, elle, était encore en développement au
moment où cette page a été relue.

Comme [QMK](term:qmk), ZMK envoie des codes de touche, et c’est toujours la
[disposition de clavier](term:keyboard-layout) de l’ordinateur qui décide des lettres. Certains
claviers du commerce le proposent en option, comme l’Advantage360 Professional de Kinesis.

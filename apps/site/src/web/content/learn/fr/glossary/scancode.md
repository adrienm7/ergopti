---
type: term
slug: scancode
locale: fr
translates: 'e9e1f435023d'
title: Scancode
term: Scancode
aliases: [code de balayage, code matériel d’une touche, scan code, HID usage ID]
summary: Un scancode est le numéro que le clavier envoie pour une touche physique. Il dit où se trouve la touche, et non quelle lettre elle va taper.
description: Ce qu’est un scancode, ce qui le distingue d’un code de touche et d’un caractère, et comment Windows, macOS et Linux le reçoivent.
---

Un appui sur une touche passe par plusieurs étapes avant de devenir une lettre. Le
scancode est la première. Il dit seulement « cette touche, à cet endroit, vient
d’être enfoncée »{en: this key, at this place, went down}, puis qu’elle vient de
remonter. Microsoft précise qu’une touche envoie un code quand on la presse et un
autre quand on la relâche.

Un clavier USB envoie un identifiant tiré des tables d’usages HID de l’USB. La
première touche de la rangée du haut envoie l’usage nommé « Keyboard q and Q ». Peu
importe que la touche porte un Q, comme en [QWERTY](term:qwerty), ou un A, comme en
[AZERTY](term:azerty). Les tables le disent clairement : un clavier allemand utilise
l’usage de Y pour sa touche Z, et c’est l’ordinateur qui fait la conversion. Windows
transforme ces usages en ses propres codes « Scan 1 » ; la position du Q, par
exemple, est `0x10`.

Le système d’exploitation convertit ensuite le scancode en
[code de touche](term:keycode) ou en
[code de touche virtuelle](term:virtual-key-code). C’est enfin la
[disposition de clavier](term:keyboard-layout) active qui décide du caractère ou du
[keysym](term:keysym). Comme le scancode ignore la disposition, les jeux s’en servent
pour les touches WASD. Un outil de remappage peut aussi déplacer une touche sans se
soucier de la disposition active. Le pilote Windows de l’application Ergoptia, par
exemple, désigne par leur scancode des touches comme `SC138` (Alt droit) dans son
code [AutoHotkey](term:autohotkey).

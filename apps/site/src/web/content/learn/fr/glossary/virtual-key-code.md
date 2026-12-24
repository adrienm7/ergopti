---
type: term
slug: virtual-key-code
locale: fr
translates: '2d97d2fafd83'
title: Code de touche virtuelle
term: Code de touche virtuelle
aliases: [code virtuel de touche, code VK, virtual-key code, virtual key code, VK]
summary: Un code de touche virtuelle est le numéro, indépendant du matériel, que Windows donne à une touche après que son pilote de clavier a lu le scancode. La touche A, par exemple, a le code 0x41.
description: Ce qu’est un code de touche virtuelle de Windows, ce qui le distingue d’un scancode, et pourquoi les codes VK_OEM varient d’un clavier à l’autre.
---

Microsoft décrit ainsi la chaîne de Windows. Le clavier envoie un
[scancode](term:scancode), une valeur propre au matériel. Le système le convertit en code de
touche virtuelle, une valeur indépendante du matériel « qui indique la fonction d’une
touche »{en: that identifies the purpose of a key}. Le message de frappe contient les deux.
Ensuite, `TranslateMessage` demande le caractère à la
[disposition de clavier](term:keyboard-layout), en tenant compte de Maj et de Verr. Maj, et
le programme reçoit un message `WM_CHAR`.

C’est la disposition elle-même qui décide du code de touche virtuelle de chaque position. En
[AZERTY](term:azerty), la première lettre en haut à gauche donne `VK_A` (0x41), alors que la
même touche physique donne `VK_Q` (0x51) en [QWERTY](term:qwerty). La plupart des programmes
lisent un raccourci comme Ctrl+Z à partir de ce code, et non de la position.

Les lettres et les chiffres ont les mêmes numéros que les majuscules et les chiffres ASCII.
Les touches de ponctuation utilisent les codes `VK_OEM_*`, et Microsoft prévient que ceux-ci
« peuvent varier d’un clavier à l’autre »{en: can vary by keyboard}. Sur un
[clavier ISO](term:iso-keyboard), par exemple, `VK_OEM_102` est la touche supplémentaire à
côté de Maj gauche.

Un [fichier KLC](term:klc-file) donne pour chaque scancode son code de touche virtuelle et ses
caractères. [AutoHotkey](term:autohotkey) accepte les deux formes : `VKnn` pour un code de
touche virtuelle et `SCnnn` pour un scancode.

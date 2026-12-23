---
type: term
slug: key-remapping
locale: fr
translates: 'f5c9fed38e26'
title: Remappage
term: Remappage
aliases:
  [remappage de touches, remapper une touche, réaffectation des touches, key remapping, rebinding]
summary: Le remappage change ce que fait une touche physique, par exemple pour que Verr. Maj devienne Ctrl, dans le micrologiciel du clavier, dans le système ou avec un programme en arrière-plan.
description: Ce qu’est le remappage de touches, les trois endroits où il peut se faire (micrologiciel, système, logiciel) et ce que chacun implique.
---

Entre le clavier et l’application, chaque appui passe par plusieurs étapes, et
chacune peut en changer le sens. Le remappage se fait donc à trois niveaux :

| Où                        | Exemples                                                                                                      | Fonctionne sur       |
| ------------------------- | ------------------------------------------------------------------------------------------------------------- | -------------------- |
| Micrologiciel du clavier  | [QMK](term:qmk), [ZMK](term:zmk)                                                                              | tous les ordinateurs |
| Disposition du système    | [KLC](term:klc-file), `.keylayout`, [XKB](term:xkb)                                                           | cet ordinateur       |
| Programme en arrière-plan | [AutoHotkey](term:autohotkey), [kanata](term:kanata), [Karabiner-Elements](term:karabiner-elements), Ergoptia | cet ordinateur       |

Une [disposition de clavier](term:keyboard-layout) est déjà un remappage : la
même touche physique donne `q` en QWERTY et `a` en AZERTY. Les programmes vont
plus loin, avec des [couches](term:layer), des macros et des touches
[tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses.
Aucun fichier de disposition ne sait décrire cela.

AutoHotkey en montre la forme la plus simple : avec la ligne `a::b`, la touche A
se comporte comme B. Sa propre documentation prévient que ce remappage n’est
« en général pas aussi pur ni aussi efficace »{en: generally not as pure and
effective} que celui du registre de Windows. C’est qu’un programme agit sur les
événements après leur lecture par le système.

Un micrologiciel suit le clavier partout, mais demande un clavier programmable.
Un logiciel convient à tous les claviers, mais doit tourner sur chaque
ordinateur. [Ergoptia](page:ergoptia) remappe par logiciel, sur Windows
(AutoHotkey), Linux (evdev) et macOS (avec un composant de Karabiner fourni),
par-dessus la disposition installée, quelle qu’elle soit.

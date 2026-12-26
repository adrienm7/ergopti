---
type: term
slug: autohotkey
locale: fr
translates: 'fa9edb266a56'
title: AutoHotkey
term: AutoHotkey
aliases: [AHK, AutoHotkey v2, script AutoHotkey]
summary: AutoHotkey est un langage de script gratuit et libre pour Windows, capable de remapper des touches, de créer des raccourcis clavier et de développer des hotstrings.
description: Ce qu’est AutoHotkey, comment il remappe les touches et définit des hotstrings, et ce que l’application Ergoptia en fait sur Windows.
---

Un script AutoHotkey est un fichier texte qui tourne en arrière-plan. Trois de
ses fonctions comptent surtout pour la frappe :

- **Le remappage.** Avec la ligne `a::b`, la touche A envoie B. La documentation
  précise que ce procédé n’est « en général pas aussi pur ni aussi
  efficace »{en: generally not as pure and effective} qu’un remappage dans le
  registre de Windows. Ce dernier demande en revanche un redémarrage à chaque
  changement.
- **Les raccourcis (<span lang="en">hotkeys</span>).** Une touche ou une
  combinaison peut lancer n’importe quel code. Un script peut donc créer des
  [couches](term:layer) et des touches [tap-hold](term:tap-hold), où un appui
  bref et un appui long font deux choses.
- **Les [hotstrings](term:hotstring).** Une abréviation tapée est remplacée par
  un texte plus long.

Une touche se désigne par son nom, par son
[code de touche virtuelle](term:virtual-key-code) (`VKnn`) ou par son
[scancode](term:scancode) (`SCnnn`). Le scancode reste valable quelle que soit
la [disposition de clavier](term:keyboard-layout) active, et la fenêtre Key
History intégrée à AutoHotkey montre le code de n’importe quelle touche.

Le pilote Windows de l’application Ergoptia est écrit en AutoHotkey v2. Il fournit les
hotstrings, les touches tap-hold et les couches de l’application sur Windows. Sur macOS,
[Hammerspoon](term:hammerspoon) s’occupe des hotstrings, et un moteur Karabiner livré
avec l’application, des tap-holds et des couches. Sur Linux, un service fondé sur evdev
fait le tout. La page des [fonctions d’Ergoptia](page:ergoptia-features) les détaille.
[Kanata](term:kanata) est une autre possibilité sur Windows.

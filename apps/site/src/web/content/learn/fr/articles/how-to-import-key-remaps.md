---
type: article
slug: how-to-import-key-remaps
locale: fr
translates: '3faa3fb26e64'
title: Comment reprendre ses remappages de touches dans Ergoptia ?
summary: Ergoptia lit les remappages de Karabiner-Elements, Kanata, KMonad, keyd, xremap, AutoHotkey, PowerToys, QMK et ZMK. Il indique lesquels ses réglages tap-hold peuvent reproduire, et donne ces réglages à copier. Il ne modifie rien tout seul, et ne peut pas tout reproduire.
description: Ce que deviennent les remappages de Karabiner, Kanata, keyd ou QMK en passant à Ergoptia. Ceux qui peuvent être reproduits, et ceux qui ne le peuvent pas.
keywords:
  - importer des règles karabiner
  - passer de kanata à ergoptia
  - importer une keymap qmk
  - remapper les touches du clavier
  - convertir un remappage autohotkey
---

Les [remappages](term:key-remapping) ne sont pas des hotstrings, ils ont donc
leur propre traitement. Ergoptia lit le fichier de remappage et indique ce que
ses réglages [tap-hold](term:tap-hold) peuvent reproduire. Sur une touche
tap-hold, un appui bref et un appui long font deux choses différentes. L’outil
fonctionne sur Windows, macOS et Linux {{data:platforms.ergoptia.linux.badge}}.

## Que contient le rapport ?

Pour l’obtenir, il suffit de déposer le fichier dans la fenêtre d’import, ou de
lancer `npm run migrate -- <file>` depuis une copie du code source. Chaque
remappage y figure, avec les réglages à copier ou la raison pour laquelle il ne
peut pas être reproduit. Rien n’est modifié automatiquement : les réglages se
copient à la main dans `tap_hold.toml`, ou se choisissent dans le menu Tap-Hold.

## Quelles touches et quelles actions peuvent être reproduites ?

Les réglages tap-hold d’Ergoptia portent sur une liste fixe de touches : Échap,
Tab, Verr. Maj, Maj, Ctrl, Alt, AltGr, les touches Windows ou Commande, Espace,
Entrée, Retour arrière, Suppr et la touche Menu. Un appui bref peut déclencher
une des actions d’Ergoptia ou garder le rôle normal de la touche. Un appui long
peut activer des modificateurs ou la [couche](term:layer) de navigation.

## Que peut-on attendre avec chaque outil ?

| Outil                                                             | Système               | Ce qui peut être reproduit                                                  | Ce qui ne peut pas l’être                                                                                                  |
| ----------------------------------------------------------------- | --------------------- | --------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| [Karabiner-Elements](article:how-to-move-from-karabiner-elements) | macOS                 | Les modifications simples, et les tap-holds dont l’appui bref a une action  | Les règles propres à une application ou à un appareil, les touches simultanées, les commandes shell, les boutons de souris |
| [Kanata](article:how-to-move-from-kanata)                         | Windows, macOS, Linux | Les variantes de `tap-hold` et les remappages simples de la première couche | Les remappages de lettres, les couches autres que la navigation, les macros, `defchords`                                   |
| KMonad                                                            | Windows, macOS, Linux | Les variantes de `tap-hold` et les remappages simples de la première couche | Les modificateurs sur la rangée de repos, les autres couches, les macros, les touches rémanentes                           |
| keyd                                                              | Linux                 | Les lignes de `[main]` comme `overload`, `layer(nav)` et `oneshot`          | Les autres couches, les combinaisons de touches, les macros, les commandes                                                 |
| xremap                                                            | Linux                 | Les remappages `modmap`, avec `held` et `alone`                             | Les raccourcis `keymap`, les entrées limitées à une application                                                            |
| [AutoHotkey](article:how-to-move-from-autohotkey)                 | Windows               | Les remappages d’une seule touche, comme `CapsLock::Esc`                    | Les raccourcis avec modificateurs, ceux qui lancent du code                                                                |
| PowerToys Keyboard Manager                                        | Windows               | Les remappages d’une touche vers une autre                                  | Les remappages vers un raccourci ou un texte, les remappages de raccourcis                                                 |
| QMK                                                               | Micrologiciel         | Les mod-taps et les layer-taps des touches de la liste ci-dessus            | Les modificateurs sur la rangée de repos, les autres touches de couche, les combinaisons de touches                        |
| ZMK                                                               | Micrologiciel         | `&mt` et `&lt` sur les touches de la liste ci-dessus                        | Les modificateurs sur la rangée de repos, les autres comportements de couche, les combinaisons de touches                  |

Un mod-tap est une touche qui garde son rôle ordinaire lors d’un appui bref et sert de
modificateur lors d’un appui long ; un layer-tap, lui, active une couche.

## Faut-il vraiment déplacer les remappages d’un micrologiciel ?

Dans QMK ou ZMK, les [modificateurs sur la rangée de repos](article:what-are-home-row-mods) (<span lang="en">home-row mods</span> en anglais),
les couches et les combinaisons de touches s’exécutent
dans le clavier lui-même. Ils le suivent donc d’un ordinateur à l’autre. Mieux vaut les y laisser,
d’autant que l’outil d’import ne peut pas les reproduire.

## Que se passe-t-il avec Karabiner-Elements sur un Mac ?

Sur macOS, Ergoptia s’appuie déjà sur Karabiner-Elements pour ses tap-holds.
Reprendre une règle dans les réglages d’Ergoptia évite donc que deux séries de
règles se superposent sur la même touche.

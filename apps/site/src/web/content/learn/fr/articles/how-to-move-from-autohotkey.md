---
type: article
slug: how-to-move-from-autohotkey
locale: fr
translates: '2110ae18a569'
title: Comment passer d’un script AutoHotkey à Ergoptia ?
summary: Il suffit de déposer le script .ahk dans la fenêtre d’import. Les hotstrings qui écrivent un texte sont importés, et les remappages simples font l’objet d’un rapport avec les réglages à copier. Ce qui lance du code reste dans AutoHotkey, qui peut tourner à côté.
description: 'Passer d’un script AutoHotkey à Ergoptia : les hotstrings importés, ce que deviennent les remappages, et ce qui doit rester dans AutoHotkey.'
keywords:
  - alternative à autohotkey
  - importer des hotstrings autohotkey
  - autohotkey sans code
---

AutoHotkey est un langage, et Ergoptia une application avec des réglages. Un script se
partage donc en deux : ses textes peuvent changer de place, son code non.

## Que se passe-t-il quand le script est déposé ?

Ergoptia lit le fichier `.ahk` et montre deux choses. La première est un aperçu de ses
[hotstrings](term:hotstring), comme pour tous les autres outils : les étapes sont
décrites dans [l’article sur l’import des extraits](article:how-to-import-snippets). La
seconde est un rapport sur ses [remappages](term:key-remapping). Le script n’est pas
modifié.

## Quels hotstrings sont repris ?

- Les lignes comme `::btw::by the way`, et les textes écrits sur plusieurs lignes.
- Les appels comme `Hotstring("::btw", "by the way")`.
- Les options pour agir tout de suite, à l’intérieur d’un mot, ou en respectant la
  casse.
- Les touches spéciales, comme Entrée, Tab ou une flèche pressée trois fois.

Un hotstring qui lance du code est laissé de côté. Quelques options n’ont pas
d’équivalent, et l’aperçu les signale.

## Que deviennent les remappages de touches ?

Le remappage d’une seule touche, comme `CapsLock::Esc`, figure dans le rapport, avec le
réglage à copier, quand Ergoptia connaît cette touche. Les raccourcis comme `^j::` et
tout ce qui lance du code y figurent aussi, avec la raison qui empêche de les reprendre.
Les détails sont dans [l’article sur l’import des
remappages](article:how-to-import-key-remaps).

## Les deux peuvent-ils tourner ensemble ?

Oui, tant qu’ils ne se partagent ni hotstring ni touche. Il faut donc retirer du script
ce qui a été importé, et garder le reste : les fenêtres, les fichiers et les fonctions
personnelles restent le domaine d’AutoHotkey.

## Quand mieux vaut-il rester sur AutoHotkey ?

AutoHotkey reste le bon choix pour qui aime écrire du code, ou quand l’essentiel du
script fait plus que taper un texte. Ergoptia devient intéressante pour ses corrections
prêtes à l’emploi, pour ses réglages sans code, ou pour retrouver les mêmes hotstrings
sur macOS et Linux {{data:platforms.ergoptia.linux.badge}}.

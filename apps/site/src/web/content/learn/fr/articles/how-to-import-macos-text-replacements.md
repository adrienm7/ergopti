---
type: article
slug: how-to-import-macos-text-replacements
locale: fr
translates: 'e01b524b142c'
title: Comment importer les remplacements de texte de macOS ?
summary: Il faut sélectionner ses remplacements de texte dans les Réglages Système et les glisser sur le bureau. Le fichier écrit par macOS se dépose ensuite dans la fenêtre d’import. Chaque raccourci et son texte sont repris, sans rien perdre.
description: 'Importer les remplacements de texte de macOS dans Ergoptia : comment les sortir des Réglages Système, ce qui change, et quand ceux de macOS suffisent.'
keywords:
  - exporter les remplacements de texte mac
  - remplacement de texte mac ne fonctionne pas
  - alternative aux remplacements de texte macos
---

macOS sait déjà remplacer quelques lettres par un texte. Ergoptia peut reprendre ces
remplacements sous forme de [hotstrings](term:hotstring), sans avoir à les retaper.

## Comment les sortir de macOS ?

1. Ouvrir les Réglages Système, puis Clavier et Remplacements de texte.
2. Sélectionner les remplacements, ou tous à la fois avec Commande + A.
3. Glisser la sélection sur le bureau. macOS écrit un fichier nommé
   `Text Substitutions.plist`.

Ce fichier se dépose dans la fenêtre d’import d’Ergoptia. La suite est la même pour
tous les outils : elle est décrite dans
[l’article sur l’import des extraits](article:how-to-import-snippets).

## Qu’est-ce qui est repris ?

Tout, car ces remplacements sont du texte simple. Ils agissent après une espace ou une
ponctuation, comme sur macOS. Un remplacement sans raccourci est seulement signalé,
puisque rien ne pourrait le déclencher.

## Que gagne-t-on ?

Apple précise que ses remplacements ne sont pas disponibles dans toutes les
applications. Ceux d’Ergoptia ne dépendent pas de l’application où l’on écrit. Un texte
peut aussi contenir une date, le presse-papiers ou la position du curseur, ce que ceux
de macOS ne font pas.

## Faut-il supprimer ceux de macOS ?

Mieux vaut les couper ou les supprimer une fois l’import vérifié, sinon les deux
risquent de se déclencher. Mieux vaut les garder s’ils servent aussi sur un iPhone ou un
iPad : Ergoptia n’existe ni sur l’un ni sur l’autre.

## Quand ceux de macOS suffisent-ils ?

Pour quelques textes courts dans les applications d’Apple, ils suffisent : rien n’est à
installer, et ils se retrouvent sur les autres appareils Apple par iCloud.

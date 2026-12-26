---
type: article
slug: how-to-move-from-textexpander
locale: fr
translates: 'ad2fa2f994b8'
title: Comment passer de TextExpander à Ergoptia ?
summary: Il faut exporter chaque groupe de TextExpander, puis déposer les fichiers dans la fenêtre d’import. Les textes, les dates, le presse-papiers et la position du curseur sont repris. Les formulaires, les scripts, les images et le partage en équipe ne le sont pas.
description: 'Reprendre ses extraits TextExpander dans Ergoptia : exporter un groupe, ce qui est importé, ce qui ne l’est pas, et quand garder TextExpander.'
keywords:
  - alternative à textexpander
  - remplacer textexpander
  - importer ses extraits textexpander
---

TextExpander exporte un groupe à la fois. Chaque fichier déposé dans Ergoptia devient
une catégorie de [hotstrings](term:hotstring).

## Comment exporter ses extraits ?

- Dans l’application web ou de bureau de TextExpander 6 et des versions suivantes, la
  page d’import et d’export sert à télécharger chaque groupe. Le fichier se termine par
  `.textexpander`. Pour un groupe partagé, il faut avoir le droit de le modifier.
- Un groupe s’exporte aussi en CSV. Un CSV ne dit pas d’où il vient : le format
  TextExpander se choisit alors dans la fenêtre d’import.
- Les versions plus anciennes gardent tout dans `~/Library/Application
Support/TextExpander/Settings.textexpander`.

Les étapes dans Ergoptia sont les mêmes pour tous les outils : elles sont décrites
dans [l’article sur l’import des extraits](article:how-to-import-snippets).

## Qu’est-ce qui est repris ?

- Le groupe, qui devient une catégorie.
- Le presse-papiers, la position du curseur et les touches spéciales.
- Les dates et les heures, avec leur format et leur décalage, par exemple sept jours
  plus tard.
- La sensibilité à la casse d’un extrait.

## Qu’est-ce qui n’est pas repris ?

Les formulaires à remplir, les extraits contenus dans d’autres, les images et tout ce
qui lance du code : AppleScript, shell et JavaScript. Un extrait qui s’adapte aux
majuscules est signalé, car Ergoptia applique ses propres règles.

## Quand mieux vaut-il garder TextExpander ?

TextExpander reste le bon choix pour partager des textes en équipe, pour remplir des
formulaires ou pour retrouver ses extraits sur un iPhone ou un iPad. Ergoptia ne propose
rien de tout cela. Ergoptia s’adresse plutôt à un usage individuel, sur Windows, macOS
ou Linux {{data:platforms.ergoptia.linux.badge}}, et elle est gratuite. Mieux vaut
conserver les fichiers exportés : ils servent de sauvegarde en cas de changement d’avis.

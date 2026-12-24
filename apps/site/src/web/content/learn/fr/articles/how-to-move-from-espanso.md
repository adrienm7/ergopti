---
type: article
slug: how-to-move-from-espanso
locale: fr
translates: 'cf60304ea53e'
title: Comment passer d’Espanso à Ergoptia ?
summary: 'Il suffit de déposer le dossier match d’Espanso dans la fenêtre d’import : rien n’est à exporter. Les déclencheurs, les dates, le presse-papiers et la position du curseur sont repris. Les formulaires, les scripts, les expressions régulières et les règles par application ne le sont pas.'
description: 'Reprendre ses abréviations Espanso dans Ergoptia : le dossier à donner, ce qui est importé, ce qui ne l’est pas, et quand mieux vaut garder Espanso.'
keywords:
  - alternative à espanso
  - quitter espanso
  - importer ses abréviations espanso
---

Espanso range ses abréviations dans des fichiers texte. Ergoptia peut donc les lire
tels quels et en faire des [hotstrings](term:hotstring). Les fichiers d’origine ne
sont pas modifiés.

## Où se trouve le dossier à donner ?

C’est le dossier nommé `match`. Il se dépose en entier : chaque fichier `.yml` qu’il
contient est lu, sous-dossiers compris.

- Windows : `%APPDATA%\espanso\match`
- macOS : `~/Library/Application Support/espanso/match`
- Linux {{data:platforms.ergoptia.linux.badge}} : `~/.config/espanso/match`

S’il a été déplacé, la commande `espanso path` indique où il se trouve. Les étapes
dans Ergoptia sont les mêmes pour tous les outils : elles sont décrites dans
[l’article sur l’import des extraits](article:how-to-import-snippets).

## Qu’est-ce qui est repris ?

- Un ou plusieurs déclencheurs pour un même texte, et le choix d’attendre la fin du
  mot.
- La position du curseur, les dates avec leur format et leur décalage, le
  presse-papiers, les choix au hasard et les variables globales.
- Les textes en HTML ou en Markdown, sans leur mise en forme.
- Les fichiers et les dossiers, qui deviennent des catégories.

Espanso remplace un déclencheur dès qu’il est tapé, même à l’intérieur d’un mot,
sauf si un mot entier est demandé. Les hotstrings importés font de même.

## Qu’est-ce qui n’est pas repris ?

Les expressions régulières, les formulaires, les listes de choix, les commandes shell,
les scripts, les images et les abréviations contenues dans d’autres. Les règles par
application ne sont pas gardées, et Ergoptia applique ses propres règles pour les
majuscules. L’aperçu signale chaque cas.

## Quand mieux vaut-il garder Espanso ?

Espanso reste le bon choix quand le travail repose sur des formulaires ou des scripts
dans un texte, ou sur les paquets partagés d’Espanso Hub. Il est gratuit, libre et
fonctionne sur les trois mêmes systèmes. Ergoptia apporte autre chose : une fenêtre de
réglages, des corrections et des [tap-holds](term:tap-hold) dans la même application.
Pour les comparer, mieux vaut n’en laisser tourner qu’un à la fois : sinon, chaque
déclencheur risque d’agir deux fois.

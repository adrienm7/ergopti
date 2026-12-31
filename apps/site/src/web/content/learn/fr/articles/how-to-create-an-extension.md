---
type: article
slug: how-to-create-an-extension
locale: fr
translates: '2ab4f4bca36f'
title: Comment créer une extension pour Ergoptia ?
summary: Une extension est un dossier qui contient un manifeste, des fichiers de hotstrings et, sur macOS et Linux, un menu à soi. Il suffit de le copier dans le dossier de configuration d’Ergoptia, de recharger l’application et de l’activer dans le menu.
description: Écrire une extension Ergoptia avec ses propres hotstrings et son menu. Les fichiers à écrire, où placer le dossier et comment l’essayer sur chaque système.
keywords:
  - extension ergoptia
  - créer une extension
  - créer un paquet de hotstrings
  - partager ses hotstrings
  - partager ses abréviations
---

Une extension réunit des [hotstrings](term:hotstring) sous un même nom. C’est un
simple dossier, facile à copier, à partager ou à ranger avec d’autres fichiers.
L’exemple de cette page fait partie du code source d’Ergoptia. L’application ne
l’installe pas, et ses fichiers sont montrés ici tels quels.

## Que propose chaque système ?

| Partie de l’extension | Windows    | macOS | Linux {{data:platforms.ergoptia.linux.badge}} |
| --------------------- | ---------- | ----- | --------------------------------------------- |
| Hotstrings            | Oui        | Oui   | Oui                                           |
| Un menu à elle        | Pas encore | Oui   | Oui                                           |

Sur Windows, les menus font partie de l’application dès sa fabrication. Elle ne
peut donc pas en ajouter un depuis un dossier. Les hotstrings de l’extension
fonctionnent quand même.

## Quels fichiers contient une extension ?

- `manifest.toml` donne le nom de l’extension.
- `hotstrings` est un dossier, avec un fichier `.toml` par groupe de hotstrings.
- `shortcuts/menu.lua` ajoute un menu. Il est facultatif.

Le nom du dossier identifie l’extension. Des minuscules, des chiffres et des
traits d’union conviennent aux noms du dossier et des fichiers de hotstrings. Le
point et les deux-points sont refusés. Ils écartent le fichier, ou toute
l’extension s’ils sont dans le nom du dossier.

## Que met-on dans le manifeste ?

Le menu affiche le texte de `name`. Les autres lignes servent à ceux qui lisent
le fichier.

::file{name="extension-manifest"}

## Comment écrire un fichier de hotstrings ?

Chaque ligne donne ce qui est tapé, puis ce qui le remplace. Les lignes sont
rangées en sections, qui s’activent une par une. La partie `_meta` donne les textes
du menu, la couleur de l’aperçu, l’ordre des sections et `delay`, le nombre de
secondes permises entre deux touches.

::file{name="extension-hotstrings"}

- `output` est le texte écrit.
- `is_word` à `true` attend un mot entier, pour ne rien changer au milieu d’un
  autre mot.
- `auto_expand` à `true` écrit le texte tout de suite. Avec `false`, il faut
  d’abord une espace ou un signe de ponctuation.
- `is_case_sensitive` à `true` distingue les majuscules des minuscules.
- `final_result` à `true` empêche le texte écrit de déclencher un autre
  hotstring.

Le signe ★ désigne la [touche magique](term:magic-key) choisie dans le menu
Hotstrings. Il n’est pas obligatoire : n’importe quels caractères peuvent
déclencher un hotstring.

## Comment ajouter un menu sur macOS et Linux ?

Ce fichier s’exécute quand Ergoptia construit son menu. Chaque `add_item` ajoute
une ligne, avec un titre et ce que fait un clic. Les lignes apparaissent sous le
nom de l’extension, dans le menu Raccourcis.

::file{name="extension-menu"}

Ce fichier est un programme, et il s’exécute avec les droits de l’application.
Une extension venue de quelqu’un d’autre mérite d’être lue avant d’être
installée.

## Où placer le dossier ?

1. Dans le menu Configuration, ouvrir la ligne sur les chemins. Elle montre le
   dossier de configuration.
2. Dans ce dossier de configuration, créer un dossier nommé `extensions`.
3. Y copier le dossier de l’extension, par exemple
   `extensions/my-words/manifest.toml`.
4. Recharger Ergoptia depuis son menu.

Une mise à jour d’Ergoptia ne touche jamais à ce dossier.

## Comment l’activer et l’essayer ?

Une nouvelle extension est désactivée.

1. Ouvrir le menu Hotstrings. L’extension a un sous-menu sous « Extensions ».
2. Tout activer avec la ligne en haut de ce sous-menu. Sur Windows, chaque groupe
   de hotstrings a cette ligne.
3. Taper `helo★` dans n’importe quel champ de texte. Le texte `Hello, world!` le
   remplace.

## Que faire si rien ne se passe ?

- L’extension n’est pas dans le menu : vérifier que son dossier est directement
  dans `extensions`, puis recharger Ergoptia.
- Un groupe manque : le nom de son fichier contient peut-être un point, ou bien une
  ligne est mal écrite. Le journal dit pourquoi.
- Le menu est là, mais rien ne s’écrit : vérifier que le groupe et ses sections
  sont activés.

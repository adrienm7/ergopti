---
type: article
slug: how-to-import-snippets
locale: fr
translates: '9ade6c7f7f8f'
title: Comment importer ses extraits d’un autre logiciel ?
summary: Ergoptia lit les exports d’autres logiciels d’abréviations et en fait des hotstrings personnels. Il suffit de déposer un fichier ou un dossier, de vérifier l’aperçu, puis de confirmer. Ce qui ne peut pas être repris, comme les formulaires et les scripts, est laissé de côté, avec la raison.
description: 'Passer de TextExpander, Espanso, Alfred, Raycast, AutoHotkey et d’autres outils à Ergoptia : ce qui est importé et ce qui ne l’est pas.'
keywords:
  - importer des extraits de texte
  - importer des snippets
  - remplacer textexpander
  - quitter espanso
  - changer de logiciel d’abréviations
  - transférer ses abréviations clavier
---

Ergoptia importe les extraits d’autres logiciels d’abréviations et les transforme
en [hotstrings](term:hotstring) personnels, c’est-à-dire en abréviations
remplacées par un texte pendant la frappe. L’import fonctionne sur Windows, macOS
et Linux {{data:platforms.ergoptia.linux.badge}}.

## Comment se passe l’import ?

Tout se trouve dans le menu de l’icône d’Ergoptia, sous Hotstrings, puis
Personnel : une entrée y permet d’importer depuis une autre application.
L’éditeur de hotstrings a lui aussi un bouton pour cela. On peut y déposer des
fichiers ou des dossiers entiers, ou coller le texte d’un export.

Un aperçu s’affiche avant que quoi que ce soit ne soit écrit. Il montre les
nouveaux déclencheurs, ceux qui existent déjà avec le même texte, et les
conflits. Chaque conflit se règle au choix : garder le hotstring en place, le
remplacer, ou importer le nouveau sous un autre déclencheur. L’aperçu indique
aussi ce qui est laissé de côté et pourquoi, ainsi que les lignes qu’il n’a pas pu
lire. Tant que l’éditeur est ouvert, l’import peut s’annuler en entier ; les
hotstrings modifiés entre-temps restent alors tels quels.

Le même import se lance depuis une copie du code source avec Node.js, par la
commande `npm run migrate`. Elle affiche un aperçu et n’écrit rien sans l’option
`--write` ; l’option `--undo` annule le dernier import. Un import écrit garde une
copie de sauvegarde du fichier de hotstrings.

## Depuis quels outils peut-on importer ?

| Outil                                                                            | Système                    | Ce qu’il faut donner à l’import                                             |
| -------------------------------------------------------------------------------- | -------------------------- | --------------------------------------------------------------------------- |
| [Alfred](article:how-to-move-from-alfred-snippets)                               | macOS                      | Un export `.alfredsnippets`, ou le dossier des extraits                     |
| [Raycast](article:how-to-move-from-raycast-snippets)                             | macOS, Windows             | Le fichier `.json` de <span lang="en">Export Snippets</span>                |
| [TextExpander](article:how-to-move-from-textexpander)                            | macOS, Windows             | Un export `.textexpander`, un groupe en CSV, ou du HTML imprimé             |
| [Espanso](article:how-to-move-from-espanso)                                      | Windows, macOS, Linux      | Le dossier `match`                                                          |
| [Text Blaze](article:how-to-move-from-text-blaze)                                | Navigateur, Windows, macOS | L’export `.json` des dossiers                                               |
| Beeftext                                                                         | Windows                    | `comboList.json`                                                            |
| [AutoHotkey](article:how-to-move-from-autohotkey)                                | Windows                    | Le script `.ahk`                                                            |
| [Remplacements de texte de macOS](article:how-to-import-macos-text-replacements) | macOS                      | Le fichier « Text Substitutions.plist »                                     |
| Correction automatique de LibreOffice et d’Office                                | Windows, macOS, Linux      | Le fichier `acor_*.dat`, ou une liste exportée par une macro Word           |
| AutoKey                                                                          | Linux                      | Le dossier `~/.config/autokey/data`                                         |
| Circut                                                                           | macOS                      | Le fichier `.circutprofile`                                                 |
| N’importe quel tableur                                                           | Tous                       | Un fichier CSV ou TSV, une colonne pour le déclencheur et une pour le texte |
| aText, Typinator, PhraseExpress, Rocket Typist, Breevy                           | Voir plus bas              | Un tableau ou un fichier d’export                                           |

## Que garde-t-on de l’ancien outil ?

Un dossier ou un groupe devient en général une catégorie. Les variables qui ont un
équivalent dans Ergoptia sont traduites : le presse-papiers, la position du
curseur, les dates, les heures et les touches spéciales, selon l’outil. Un format
de date sans équivalent exact est remplacé par un format proche ou abandonné, et
l’aperçu le signale. La façon dont un déclencheur agit, tout de suite ou après une
espace ou une ponctuation, est conservée quand les deux outils s’y prêtent.

## Qu’est-ce qui est laissé de côté ?

Tout ce qui demande une valeur, lance du code ou contient un autre extrait ne peut
pas être repris. C’est le cas des formulaires et des champs à remplir, des scripts
et des renvois à d’autres extraits. Les images sont elles aussi laissées de côté, de même
que les déclencheurs par expression régulière. Rien ne disparaît en silence :
l’aperçu cite chaque entrée avec la raison.

## Que faut-il savoir sur aText, Typinator, PhraseExpress, Rocket Typist et Breevy ?

Pour ces outils, les tests de l’import s’appuient sur des fichiers d’exemple
écrits exprès, et non sur de vrais exports. Les étapes d’export n’ont pas non plus
été vérifiées avec les versions actuelles. Il se peut aussi que leurs formats ne
soient documentés qu’en partie. L’aperçu mérite donc une lecture attentive avant
de confirmer.

- **aText** : il faut exporter les éléments en CSV et choisir le format « aText ».
  Ses variables ne sont pas documentées publiquement, si bien que le texte est
  importé tel quel, accolades comprises.
- **Typinator** : un jeu s’exporte en texte séparé par des tabulations ou en CSV,
  et non dans son propre format `.tyset`. Le format à choisir est « Typinator ».
- **PhraseExpress** : la structure de sa base de données n’est pas publiée. La
  solution est de copier les colonnes de l’abréviation et du texte dans un tableur,
  avec l’en-tête `autotext,phrase,description,folder`, d’enregistrer le tout en CSV
  et de choisir « PhraseExpress ».
- **Rocket Typist** : glisser le dossier ou les extraits dans le Finder donne des
  fichiers `.rtfolder` ou `.rockettypist`.
- **Breevy** : l’import prend la bibliothèque `.bvy`. La touche de déclenchement de
  Breevy n’a pas d’équivalent, et les extraits qui en dépendent sont donc signalés.

## Que faire si un fichier n’est pas reconnu ?

L’import affiche alors un rapport sur la structure du fichier : les noms des clés
et des éléments, le nombre de lignes et de colonnes. Il ne contient jamais de
déclencheur, de texte ni de valeur, et peut donc être envoyé pour demander la prise
en charge du format.

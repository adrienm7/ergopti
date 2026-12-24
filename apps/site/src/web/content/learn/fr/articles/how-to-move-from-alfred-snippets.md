---
type: article
slug: how-to-move-from-alfred-snippets
locale: fr
translates: 'b57c2749fa0c'
title: Comment reprendre ses extraits Alfred dans Ergoptia ?
summary: Il faut exporter chaque collection depuis Alfred, ou déposer son dossier d’extraits dans la fenêtre d’import. Les mots-clés, les dates, le presse-papiers et la position du curseur sont repris. Les extraits contenus dans d’autres et les extraits sans mot-clé ne le sont pas.
description: 'Reprendre ses extraits Alfred dans Ergoptia : exporter une collection, ce qui est importé, ce qui ne l’est pas, et pourquoi garder Alfred à côté.'
keywords:
  - exporter les snippets alfred
  - alternative aux snippets alfred
  - importer alfredsnippets
---

Seuls les extraits changent de place. Alfred reste le lanceur du Mac : les deux
applications n’ont pas le même rôle et peuvent fonctionner ensemble.

## Comment exporter ses collections ?

1. Ouvrir les préférences d’Alfred, puis <span lang="en">Features</span> et
   <span lang="en">Snippets</span>.
2. Faire un clic droit sur une collection, dans la liste de gauche, et choisir de
   l’exporter.
3. Enregistrer le fichier `.alfredsnippets`, puis recommencer pour chaque
   collection.

L’export n’est pas obligatoire. Le dossier suivant peut aussi être déposé tel quel dans
la fenêtre d’import :
`~/Library/Application Support/Alfred/Alfred.alfredpreferences/snippets`. Quand les préférences sont
synchronisées ailleurs, il faut prendre le dossier `snippets` qui s’y trouve. Les étapes
dans Ergoptia sont les mêmes pour tous les outils : elles sont décrites dans [l’article
sur l’import des extraits](article:how-to-import-snippets).

## Qu’est-ce qui est repris ?

- Chaque collection, qui devient une catégorie ; son préfixe et son suffixe sont ajoutés
  à chaque mot-clé.
- Le presse-papiers et son historique, avec leurs transformations, comme la mise en
  majuscules.
- La position du curseur, les dates, les heures, les calculs de dates et les valeurs
  aléatoires.

Un extrait qui se déclenchait tout seul continue de le faire, dès que son mot-clé est
tapé. Les autres attendent une espace ou une ponctuation.

## Qu’est-ce qui n’est pas repris ?

Les extraits contenus dans d’autres, et les extraits sans mot-clé, qui ne servent que
depuis la fenêtre d’Alfred. Les styles de date court, moyen, long et complet deviennent
le format de date habituel d’Ergoptia, et l’aperçu les signale.

## Faut-il couper le remplacement automatique dans Alfred ?

Oui, une fois l’import vérifié. Sinon les deux applications voient le même mot-clé, et
risquent de le remplacer toutes les deux. Le reste d’Alfred n’est pas touché.

## Quand mieux vaut-il garder les extraits d’Alfred ?

Ils restent le bon choix pour qui travaille uniquement sur Mac, possède déjà le
Powerpack et aime chercher ses textes dans la fenêtre d’Alfred. Passer à Ergoptia
devient intéressant pour retrouver les mêmes [hotstrings](term:hotstring) sur Windows et
Linux {{data:platforms.ergoptia.linux.badge}}, ou pour corriger le texte pendant la
frappe.

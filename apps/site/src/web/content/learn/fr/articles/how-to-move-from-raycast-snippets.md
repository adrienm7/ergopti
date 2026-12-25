---
type: article
slug: how-to-move-from-raycast-snippets
locale: fr
translates: '709bcff8ce58'
title: Comment reprendre ses extraits Raycast dans Ergoptia ?
summary: Il faut lancer la commande Export Snippets de Raycast, puis déposer le fichier dans la fenêtre d’import. Les mots-clés, les dates, le presse-papiers, la sélection et le curseur sont repris. Les arguments qui demandent une valeur et les extraits sans mot-clé ne le sont pas.
description: 'Reprendre ses extraits Raycast dans Ergoptia : la commande d’export, ce qui est importé, ce qui ne l’est pas, et pourquoi garder Raycast à côté.'
keywords:
  - exporter les snippets raycast
  - alternative aux snippets raycast
  - importer ses extraits raycast
---

Seuls les extraits changent de place. Raycast reste le lanceur : les deux applications
n’ont pas le même rôle et peuvent fonctionner ensemble.

## Comment exporter ses extraits ?

1. Ouvrir Raycast et lancer la commande <span lang="en">Export Snippets</span>.
2. Enregistrer le fichier `.json`.

L’export complet des réglages de Raycast ne convient pas : ce fichier est chiffré, et
Ergoptia ne peut pas le lire. Les étapes dans Ergoptia sont les mêmes pour tous les
outils : elles sont décrites dans
[l’article sur l’import des extraits](article:how-to-import-snippets).

## Qu’est-ce qui est repris ?

- Le presse-papiers et son historique, le texte sélectionné et la position du curseur.
- Les dates et les heures, avec leur format et leur décalage.
- La création d’un identifiant unique, et les transformations, comme la mise en
  majuscules ou le retrait des espaces.

Raycast remplace un mot-clé dès qu’il est tapé, et le [hotstring](term:hotstring)
importé fait de même.

## Qu’est-ce qui n’est pas repris ?

- Les arguments, qui demandent une valeur avant d’écrire le texte.
- Les extraits contenus dans d’autres.
- Les extraits sans mot-clé, qui se collent seulement depuis la liste de Raycast.

## Faut-il couper le remplacement automatique dans Raycast ?

Oui, une fois l’import vérifié. Sinon les deux applications voient le même mot-clé, et
risquent de le remplacer toutes les deux. Le reste de Raycast n’est pas touché.

## Quand mieux vaut-il garder les extraits de Raycast ?

Ils restent le bon choix quand les textes demandent des valeurs, ou quand Raycast sert
déjà toute la journée : sa formule gratuite les comprend. Passer à Ergoptia devient
intéressant sur Linux {{data:platforms.ergoptia.linux.badge}}, ou pour corriger le texte
pendant la frappe. Sur Windows, Ergoptia remplace aussi une abréviation à l’intérieur
d’un mot, ce que Raycast ne fait pas.

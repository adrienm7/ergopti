---
type: term
slug: autocorrection
locale: fr
translates: '43cbc6a881e2'
title: Autocorrection
term: Autocorrection
aliases: [correction automatique, correcteur automatique, autocorrect, AutoCorrect]
summary: L’autocorrection remplace automatiquement une faute de frappe, comme dnas, par le mot voulu, comme dans, dès que le mot est terminé.
description: Ce qu’est l’autocorrection, ce qui sépare une liste de fautes d’un correcteur orthographique et comment font QMK, AutoHotkey et Ergoptia.
---

L’autocorrection rattrape un mot juste après sa frappe. Dans sa forme la plus
simple, c’est une liste de fautes connues et de leurs corrections, consultée au
fil du texte : `teh` devient <span lang="en">the</span>, pour reprendre
l’exemple d’Apple. D’autres systèmes y ajoutent des dictionnaires et des
suggestions, et devinent le mot voulu au lieu de le chercher dans une liste
figée.

L’autocorrection par liste est un cas particulier du
[développement d’abréviations](term:text-expansion), où
l’[abréviation](term:abbreviation) est la faute de frappe :

- Les remplacements de texte de macOS peuvent contenir des corrections
  personnelles.
- La documentation d’AutoHotkey renvoie vers un script AutoCorrect d’environ
  4 700 fautes courantes en anglais, établi à partir des listes de Wikipédia.
- La fonction Autocorrect de QMK tourne dans le clavier lui-même. Elle garde en
  mémoire les dernières frappes et, quand elles se terminent par une faute
  connue, envoie de quoi la corriger.

Le principal danger est la faute qui est aussi un vrai mot, ou un morceau de
mot. La documentation d’Espanso montre pourquoi les règles ne se déclenchent en
général que sur des mots entiers : remplacer `ther` par
<span lang="en">there</span> transformerait aussi <span lang="en">other</span>
en <span lang="en">othere</span>.

[Ergoptia](page:ergoptia-hotstrings) est livrée avec des autocorrections pour le
français et l’anglais, sur Windows, macOS et Linux
{{data:platforms.ergoptia.linux.badge}}. Certaines mettent par exemple
l’apostrophe typographique dans les contractions anglaises (`i'm` donne
<span lang="en">I’m</span>). Elles attendent un caractère de fin ordinaire,
alors que ses abréviations se terminent par ★.

::demo{name="hotstring-demo"}

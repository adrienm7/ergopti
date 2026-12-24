---
type: term
slug: abbreviation
locale: fr
translates: '1e0b6ac05c91'
title: Abréviation
term: Abréviation
aliases: [déclencheur, raccourci de texte, abbreviation, trigger]
summary: Dans un logiciel d’abréviations, l’abréviation est la courte suite de caractères tapée, comme rdv, que le programme remplace par un texte plus long, comme rendez-vous.
description: Ce qu’est une abréviation dans un logiciel d’abréviations, comment en choisir de bonnes et comment éviter qu’elles se confondent avec de vrais mots.
---

L’abréviation est ce que l’on tape, le texte développé ce que l’on obtient.
AutoHotkey parle d’« abréviation déclencheuse », Espanso de « déclencheur » et
macOS de texte à remplacer.

Une bonne abréviation est courte, facile à retenir, et n’est jamais un vrai mot,
sans quoi elle se développe par accident. La documentation d’Espanso en donne un
exemple avec une faute de frappe : une règle pour `ther` transformerait aussi le
mot anglais <span lang="en">other</span> en <span lang="en">othere</span>. Pour
l’éviter, elle ne doit se déclencher que sur des mots entiers.

Plusieurs précautions évitent ces accidents :

- choisir des groupes de lettres qui n’existent pas dans la langue, comme `bjr`
  ou `qqch` ;
- terminer par un [caractère déclencheur](term:trigger-character) réservé à cet
  usage, ce qui rend même un vrai mot utilisable (`a★` donne « ainsi ») ;
- se limiter aux mots entiers, ce qu’AutoHotkey fait par défaut.

Beaucoup d’abréviations reprennent les habitudes des messageries et de la prise
de notes, comme `asap`, `imo` ou `idk` en anglais.
[Ergoptia](page:ergoptia-hotstrings) contient ces abréviations anglaises,
terminées par ★ (`asap★`, `imo★`, et `idk★` pour <span lang="en">I don't
know</span>), et permet d’ajouter les siennes.

::demo{name="hotstring-demo"}

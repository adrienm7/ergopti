---
type: term
slug: snippet
locale: fr
translates: '81107cf40c5f'
title: Extrait
term: Extrait
aliases: [extrait de texte, extrait de code, modèle de texte, snippet, boilerplate]
summary: Un extrait est un bloc de texte ou de code réutilisable, souvent avec des champs à remplir. On l’insère avec une courte abréviation ou depuis un menu, au lieu de le taper en entier.
description: Ce qu’est un extrait (snippet), ce qui le distingue d’un simple hotstring, et comment les outils gèrent les champs et la place du curseur.
---

Un [hotstring](term:hotstring) remplace d’habitude un mot par une expression. Un
extrait (<span lang="en">snippet</span> en anglais) est plus gros : un modèle d’e-mail,
un bloc HTML, une boucle dans du code. Visual Studio Code décrit les extraits comme
« des modèles qui facilitent la saisie de portions de code répétitives, comme des
boucles ou des instructions conditionnelles »{en: templates that make it easier to enter repeating code patterns, such as loops or conditional-statements}.

Ce qui fait d’un extrait plus qu’un simple texte, ce sont ses parties à remplir :

- **La place du curseur.** Une fois l’extrait inséré, le curseur se trouve là où la
  frappe va continuer. La documentation d’Espanso montre `:div` qui devient
  `<div></div>`, avec le curseur entre les deux balises.
- **Les arrêts de tabulation et les champs.** Dans VS Code, `$1` et `$2` marquent des
  endroits que l’on atteint avec Tab, et `${1:name}` en remplit un d’avance avec un
  texte modifiable.
- **Les variables.** La date, le presse-papiers ou le nom du fichier prennent leur
  valeur au moment de l’insertion.

Les éditeurs de code proposent les extraits dans un menu ou pendant la complétion. Les
[logiciels d’abréviations](term:text-expansion), eux, les insèrent à partir d’une
[abréviation](term:abbreviation), dans toutes les applications. Les hotstrings
personnels d’Ergoptia peuvent servir d’extraits : une entrée de type modèle peut placer
le curseur avec `{cursor}` et insérer le presse-papiers ou la date.

Des extraits rangés dans un autre logiciel peuvent aussi y être repris : c’est le sujet
de l’article [sur l’import des extraits](article:how-to-import-snippets).

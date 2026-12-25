---
type: term
slug: corpus
locale: fr
translates: '8ace230761f0'
title: Corpus
term: Corpus
aliases: [corpus de texte, texte de référence, text corpus, corpora]
summary: Un corpus est un grand ensemble de textes réels qui sert à compter combien de fois reviennent les lettres et les suites de lettres.
description: Ce qu’est un corpus dans l’analyse des dispositions de clavier, pourquoi le choix des textes change les résultats et lesquels Ergopti utilise.
---

En linguistique, un corpus est un ensemble de données sur la langue. Un
[analyseur](term:layout-analyzer) de dispositions le réduit à un compte des
caractères, des [bigrammes](term:bigram) et des [trigrammes](term:trigram), les
suites de deux et de trois touches. Il se demande ensuite comment une
disposition les taperait.

Le choix a son importance. D’après Carpalx, c’est le texte de départ qui décide
si une disposition conviendra à d’autres textes : il doit ressembler à ce que la
personne écrit vraiment. Le Keyboard Layouts Doc montre que le classement des
lettres change d’une source à l’autre. Sur des sites de frappe comme TypeRacer
ou MonkeyType, le H est à peu près aussi courant que le R. Une disposition
réglée pour des romans anglais peut donc mal convenir à des e-mails en français
ou à du code.

La préparation des corpus varie elle aussi. Oxeylyzer, par exemple, a des règles
qui transforment une majuscule en un appui simulé sur Maj suivi de la minuscule,
et d’autres qui uniformisent la ponctuation inhabituelle.

L’analyseur d’Ergopti est livré avec des corpus dans plusieurs langues
(littérature, encyclopédie, actualités, listes de phrases et de mots, code),
dont les licences sont consignées dans un registre. On peut aussi y coller son
propre texte, et Ergoptia peut lui transmettre le compte de ce que l’on tape sur
son ordinateur, sans qu’aucun texte n’en sorte.

::demo{name="ngram-counter"}

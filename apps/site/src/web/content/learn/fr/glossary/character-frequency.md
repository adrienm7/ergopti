---
type: term
slug: character-frequency
locale: fr
translates: 'b49ed251e15c'
title: Fréquence des caractères
term: Fréquence des caractères
aliases: [fréquence des lettres, lettres les plus fréquentes, character frequency, letter frequency]
summary: La fréquence des caractères indique à quel point chaque lettre, chiffre ou symbole revient dans un texte, en général sous forme de part de tous les caractères.
description: Ce qu’est la fréquence des caractères, pourquoi elle change selon la langue et le texte, et ce que les dispositions de clavier en font.
---

C’est la première chose que l’on regarde pour concevoir une disposition, car les
lettres les plus courantes doivent aller sur les touches les plus faciles. Le
projet Colemak Mod-DH, par exemple, donne les dix touches les plus faciles aux
dix lettres les plus fréquentes de l’anglais.

Pour l’anglais, le compte fait par Peter Norvig sur les données de Google Books
donne l’ordre « ETAOIN SRHLDCU », E en tête. Dans le corpus anglais du Keyboard
Layouts Doc, ce sont E, T, O, A, I et N qui arrivent les premiers. Le document
précise toutefois que les résultats varient avec le corpus. Une fréquence vaut
donc toujours pour un texte donné, jamais pour tous.

Les autres langues ont leurs propres fréquences. La documentation d’Oxeylyzer
note que le é représente environ 2,3 % des caractères en français, plus que
certaines lettres de l’alphabet de base. Il peut donc mériter sa propre touche.
Dans le corpus Wikipédia en français d’Ergopti, les lettres les plus fréquentes
sont {{data:examples.top_letters.fr_wikipedia_1m}}.

La fréquence ne suffit pourtant pas à faire une disposition. Ce sont les lettres
qui se suivent, les [bigrammes](term:bigram), qui décident des roulements et des
bigrammes de même doigt, où un doigt tape deux touches de suite.

L’article [sur les touches qui servent le plus](article:most-used-keys-on-a-keyboard)
compte les frappes plutôt que les lettres, avec la barre d’espace et Maj.

::demo{name="ngram-counter"}

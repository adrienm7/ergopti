---
type: term
slug: magic-key
locale: fr
translates: '5ad3378bda8f'
title: Touche magique
term: Touche magique
aliases: [touche ★, touche adaptative, magic key, adaptive key, alternate repeat key]
summary: Une touche magique est une touche dont le résultat dépend de ce qui vient d’être tapé. Un seul appui peut ainsi finir une suite de lettres fréquente ou pénible.
description: Ce qu’est une touche magique, d’où vient l’idée (Alternate Repeat Key de QMK, Magic Sturdy) et ce que fait la touche ★ d’Ergopti.
---

Une touche normale tape toujours la même chose. Une touche magique, elle,
regarde d’abord le caractère précédent, puis choisit : après `r`, elle peut
taper `l`, et après `c`, `y`. Ses règles sont choisies pour qu’elle remplace une
deuxième touche qui serait pénible à atteindre. Souvent, elle évite ainsi un
[bigramme de même doigt](term:same-finger-bigram), où le même doigt tape deux
touches de suite.

L’idée est née de la fonction Repeat Key de QMK, qui répète la dernière touche.
Sa variante, l’Alternate Repeat Key, donne une « alternative » à cette touche.
La documentation de QMK montre comment s’en servir pour éliminer des bigrammes
de même doigt, et même pour taper des mots entiers. Ikcelaks, qui crée des
dispositions, l’appelle la touche « magique » dans sa disposition Magic Sturdy,
construite sur l’Alternate Repeat Key. Elle y tape `L` après `R`, et `Y` après
`C`, `P`, `D`, `G` ou `W`. Une simple [touche de répétition](term:repeat-key)
est la touche magique la plus élémentaire, car elle n’a qu’une règle : « taper à
nouveau le dernier caractère »{en: type the last character again}.

La touche ★ d’[Ergopti](page:ergopti) fonctionne par logiciel, grâce à
[Ergoptia](page:ergoptia-hotstrings), sur Windows, macOS et Linux
{{data:platforms.ergoptia.linux.badge}}. Elle termine une abréviation (`mrc★`
donne « merci ») et double la lettre précédente quand aucune abréviation ne
correspond. Avec Ergopti, elle prend la place du `j`, que l’on obtient
autrement : `,a` donne « ja ». Son caractère se choisit dans les réglages.
Ergoptia sait aussi imiter la touche magique d’une autre disposition, avec des
règles de la forme « après ce texte, taper celui-là »{en: after this text, type
that}.

En contrepartie, ce que tape une touche dépend désormais du contexte, ce qui
demande du temps à apprendre et se montre difficilement sur une disposition
imprimée.

::demo{name="magic-key-demo"}

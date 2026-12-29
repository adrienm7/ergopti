---
type: article
slug: what-changed-in-each-ergopti-version
locale: fr
translates: 'b395e03cb10b'
title: Ce qui a changé dans Ergopti, version par version
summary: Depuis sa première version publique, la 1.1, Ergopti déplace quelques touches à la fois. Certains changements ont un peu dégradé ses mesures en échange de confort, surtout en anglais.
description: Les changements de chaque version de la disposition de clavier Ergopti, de la 1.1 à la 2.2.1, avec la raison de chacun et ce qu’il a coûté.
keywords:
  - versions d’ergopti
  - changelog ergopti
  - ergopti 2.0
---

Voici les notes que l’auteur d’Ergopti a gardées avec chaque version. Une version
qui change le premier chiffre déplace beaucoup de lettres. Les autres déplacent
quelques touches ou corrigent des erreurs.

## Version 1.1, octobre 2024 : ouverte à tous

La version 1.1 est la première montrée au public. Elle a fixé les quelques lettres
qui bougeaient encore d’une version de test à l’autre.

## Version 2.0, janvier 2025 : deux rangées échangées

À la main droite, la rangée du bas et celle du haut ont échangé leurs places, ce qui
a déplacé 8 touches. Chaque doigt a gardé les mêmes lettres : la part des
[paires tapées par un même doigt](term:same-finger-bigram) n’a donc pas changé. Le but
était le confort :

- `TH` et `SH`, en anglais, ainsi que `ND`, sont devenues bien plus faciles à taper.
- Le `M` s’est rapproché du `P`, sur la même rangée.

Le majeur et l’annulaire sont longs et montent plus facilement. L’index est plus
court et préfère la rangée du bas. Il y a eu un prix : le `L`, fréquent en français,
est passé sur une touche un peu moins accessible.

## Version 2.1, janvier 2025 : le C et le G échangés

Les analyseurs notent cette version un peu moins bien. `CT`, désormais tapée par un
seul doigt, est plus fréquente que l’ancienne `SC`. L’auteur a gardé ce changement
pour trois raisons :

- Le `C` est plus facile à atteindre.
- `CH` roule maintenant vers l’intérieur, du côté du pouce.
- Le `C` et le `D` ne sont plus sur le même doigt, ce qui aide pour la commande `cd`
  d’un terminal.

## Version 2.2, octobre 2025 : symboles et touches mortes

- `€`, `%` et `=` ont changé de place sur la rangée des chiffres. Le `$` se tape
  directement, et le `€` avec AltGr.
- Les petits chiffres en exposant sont arrivés sous AltGr, et ceux en indice sous
  AltGr et Maj.
- Les [touches mortes](term:dead-key) sont devenues plus complètes et plus faciles à
  retenir.

## Version 2.2.1, janvier 2026 : corrections

- `-` et `_` étaient inversés sur une touche morte ; ils sont revenus dans l’ordre.
- `í` et `Í`, qui manquaient, ont été ajoutés.
- Le `/` est devenu plus facile à taper après une touche morte, ce qui aide pour les
  dates.
- Le pilote Windows ne prend plus Ctrl avec Alt pour AltGr, ce qui libère ces
  raccourcis.
- Les systèmes Linux récents ont reçu une installation plus propre, qui ne change
  aucun fichier du système.

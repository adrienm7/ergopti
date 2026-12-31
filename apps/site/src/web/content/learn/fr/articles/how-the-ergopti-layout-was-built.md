---
type: article
slug: how-the-ergopti-layout-was-built
locale: fr
translates: '1f7140375ccf'
title: Comment la disposition Ergopti a été construite, en trois étapes
summary: Ergopti a été construite en trois étapes. Toutes les voyelles sont allées à gauche, pour que les mains alternent. Les lettres les plus utilisées ont ensuite rejoint la rangée de repos. Enfin, des échanges de lettres ont réduit les paires de même doigt et les ciseaux, en gardant le plus de roulements possible.
description: Les trois étapes de conception de la disposition de clavier Ergopti, la raison des voyelles à gauche et ce que ce choix coûte pour les raccourcis.
keywords:
  - créer une disposition de clavier
  - concevoir une disposition de clavier
  - voyelles à gauche clavier
  - conception d’ergopti
  - alternance des mains clavier
---

La plupart des dispositions qui cherchent le confort suivent une recette semblable.
Le site d’Ergopti décrit celle de son auteur, qui tient en trois étapes, faciles à
énoncer mais difficiles à réussir.

## Étape 1 : partager les touches entre les deux mains

La première étape a consisté à répartir les touches entre la main gauche et la main
droite. L’objectif est d’obtenir le plus d’[alternance des mains](term:alternation)
possible : les touches qui se suivent le plus souvent doivent être tapées par des
mains différentes.

Pour y parvenir, toutes les voyelles ont été placées du même côté du clavier. Comme
elles sont le plus souvent précédées et suivies de consonnes, on obtient aussitôt
beaucoup de changements de main. L’idée est loin d’être nouvelle : presque toutes les
dispositions alternatives l’appliquent déjà, comme le [Dvorak](term:dvorak), le
[bépo](term:bepo) et [Optimot](term:optimot).

### Pourquoi les voyelles sont à gauche

Dans Ergopti, les voyelles sont du côté gauche, parce que la plupart des claviers
standards y ont moins de touches. L’auriculaire droit dispose en effet de trois
colonnes, alors que l’auriculaire gauche n’en a qu’une.

Ces emplacements supplémentaires sont précieux, surtout pour les langues qui ont
besoin de plus de caractères, comme le français avec ses lettres accentuées. Or les
consonnes sont bien plus nombreuses que les voyelles, même en comptant les voyelles
accentuées du français. Les placer du côté qui a le plus de touches était donc
logique.

### Ce que cela coûte : les raccourcis

Le seul problème de cette approche est que des raccourcis utiles quittent la main
gauche. Ils se font avec des consonnes, comme Ctrl + C pour copier ou Ctrl + V pour
coller. Ergopti a une solution pour que ce ne soit pas gênant : ces raccourcis
sont dupliqués sur les voyelles accentuées.

## Étape 2 : rapprocher des doigts les touches les plus utilisées

La deuxième étape a été de placer les touches les plus utilisées au plus près des
doigts. Ceux-ci sont censés reposer sur la [rangée de repos](term:home-row), la
rangée de lettres du milieu. Il est donc naturel d’y mettre les lettres les plus
courantes, pour réduire les déplacements.

Certaines touches sont aussi plus accessibles que d’autres sur un clavier standard,
car les doigts n’ont pas tous la même longueur. En AZERTY et en QWERTY, par exemple, la touche
du C est plus facile à atteindre que celle du R, car l’index gauche descend plus aisément
qu’il ne monte. Les lettres les plus utilisées sont donc allées sur la rangée de repos. Les
autres se sont réparties sur les autres rangées, selon la facilité d’accès de chaque
emplacement.

## Étape 3 : échanger des lettres pour éliminer les paires gênantes

La troisième étape a été de déplacer des lettres pour réduire au maximum les
[bigrammes de même doigt](term:same-finger-bigram) (deux touches d’affilée tapées par
le même doigt) et les [ciseaux](term:scissor). Il fallait en même temps obtenir le plus
de [roulements](term:roll) possible. Là encore, les roulements étaient la priorité depuis
le tout début du projet.

Cette étape a été la plus difficile, car intervertir deux touches suffit à transformer
une excellente disposition en une disposition très moyenne. Il faut garder en tête les
[bigrammes](term:bigram) les plus fréquents et s’assurer que déplacer une touche ne va
pas empirer la situation ailleurs.

## Le résultat

Ces trois étapes expliquent la forme générale d’Ergopti. Certains détails viennent du
même raisonnement, comme la lettre E placée sous le majeur plutôt que sous l’index. C’est
le sujet de
[Pourquoi Ergopti met le E sous le majeur](article:why-ergopti-puts-e-where-it-is).
D’autres sont des compromis, que l’auteur reconnaît ouvertement dans
[Les compromis connus d’Ergopti sur la place des touches](article:ergopti-known-compromises-in-key-placement).

Il est possible de mener ce genre de recherche en laissant un ordinateur faire les
échanges. [Optimiser une disposition, dans Ergopti Lab](page:lab-optimise) essaie des
arrangements de touches sur un corpus et garde celui que l’analyseur note le mieux.

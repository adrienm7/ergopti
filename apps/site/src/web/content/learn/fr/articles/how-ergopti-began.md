---
type: article
slug: how-ergopti-began
locale: fr
translates: '53f58f54f6b5'
title: La genèse d’Ergopti, et d’où vient son nom
summary: Ergopti est née début 2022, quand son auteur a préféré créer sa propre disposition plutôt que d’en apprendre une de plus. D’abord nommée Optim7, elle s’est éloignée d’Optimot pour gagner des roulements. Après HyperTexte, un mot trop courant, elle a tiré son nom de l’ergonomie et de l’optimisation.
description: Les origines de la disposition de clavier Ergopti, racontées par son auteur, du bépo et d’Optimot à Optim7, puis HyperTexte, et ce que veut dire le nom Ergopti.
keywords:
  - histoire d’ergopti
  - ergopti optimot
  - optim7
  - ergopti signification
  - origine du nom ergopti
  - disposition hypertexte
  - ergopti ou bépo
  - créateur d’ergopti
  - créer sa disposition de clavier
---

Au départ, [Ergopti](page:ergopti) n’était pas un projet de nouvelle disposition de
clavier : c’était un moyen de ne plus avoir à en apprendre de nouvelles. Cet article
reprend le récit que l’auteur en a fait sur le site d’Ergopti, à la première
personne.

## Du bépo à Optimot

L’histoire remonte à début 2022, quand j’ai découvert la disposition
[Optimot](https://optimot.fr/). J’utilisais alors le [bépo](https://bepo.fr/) depuis
déjà de nombreuses années.

Les améliorations d’Optimot par rapport au bépo sont réelles. On y trouve beaucoup
moins de [bigrammes de même doigt](term:same-finger-bigram) (SFB : deux touches
d’affilée tapées par le même doigt), et les lettres y sont mieux placées pour
l’anglais. Mais l’idée d’apprendre Optimot, pour peut-être découvrir ensuite une
disposition encore meilleure, ne m’attirait guère.

## Construire la mienne

Je ne voulais pas passer mon temps à apprendre de nouvelles dispositions, toutes
meilleures les unes que les autres. La solution a été radicale : développer la
mienne, optimisée pour mes besoins.

Cela demande beaucoup de temps. Il faut d’abord comprendre ce qui fait une bonne
disposition. On réarrange ensuite les touches pour en créer une au moins aussi bonne que
celles qui existent déjà, si ce n’est meilleure. Enfin, il faut la tester soi-même,
car certains défauts n’apparaissent pas sur un
[analyseur de disposition](term:layout-analyzer) théorique. Et pour la tester, il
faut réapprendre à taper depuis le début, à chaque nouvelle disposition essayée.

## Optim7, une série de variantes d’Optimot

Les premières versions du projet, baptisées
[Optim7](https://bepo.fr/wiki/Utilisateur:Adrien_Moyaux), étaient des dérivés directs
d’Optimot. L’objectif initial était d’améliorer les scores sur les analyseurs et de
corriger des choix qui ne me convenaient pas. Je voulais par exemple les chiffres
sans Maj, ce qu’Optimot ne propose pas, car son créateur a préféré mettre des
symboles à cet endroit. La façon dont Ergopti a ensuite traité les chiffres et les
symboles est racontée dans
[Les symboles sur AltGr, les chiffres sans Maj](article:ergopti-altgr-symbols-and-direct-numbers).

## Un autre chemin : les roulements d’abord

Ergopti s’est rapidement éloignée d’Optimot sur plusieurs points fondamentaux. L’un
des plus importants était ma volonté d’optimiser les [roulements](term:roll),
c’est-à-dire deux touches d’une même main, tapées par des doigts différents dans un
seul mouvement fluide. Cela m’a amené à essayer de nombreux ordres de lettres pour
la [rangée de repos](term:home-row), surtout du côté droit, avec les consonnes.

L’un des choix majeurs a été l’ordre **S N T R** sur la rangée de repos à droite,
au lieu du **T S R N** du bépo et d’Optimot. NT est la paire de consonnes la plus
fréquente : il est donc logique de la placer sous deux doigts voisins. En prime, NTR
se tape aussi en roulement.

L’ordre final de ces quatre lettres a été conçu pour taper en roulement le plus
possible de paires de consonnes, ce qui rend la frappe fluide. Seuls ST et TS (comme dans « STATS ») n’en profitent pas, car il était
impossible de tout avoir en même temps.

En résumé, Ergopti a été **pensée dès le départ pour maximiser les roulements sans
sacrifier l’[alternance des mains](term:alternation)**. Elle a à peu près la même
alternance que le bépo ou Optimot. Ce qui change surtout, ce sont les lettres qui
roulent, comme NT et NTR. La méthode suivie est décrite dans [Comment la disposition
Ergopti a été construite](article:how-the-ergopti-layout-was-built).

## Ce qui a changé en route, et ce qui est resté

La disposition a beaucoup évolué au fil du temps. La touche située sous l’index
gauche, en particulier, a changé plusieurs fois : Q, puis P, puis W. Finalement, une
touche spéciale, ★, y a été créée, et le É est passé à l’annulaire gauche.

La création d’Ergopti s’est étalée sur plusieurs années, mais près de 90 % de la
disposition est restée constante. Il s’agissait surtout de déplacer quelques lettres,
ce qui imposait de temps en temps une courte phase de réapprentissage. La plupart de
ces changements se sont toutefois révélés inutiles. C’est pourquoi il n’y a pas de
différence majeure entre les premières versions d’Optim7 et la version finale
d’Ergopti.

La première version présentée au public a été Ergopti 1.1, en octobre 2024. Elle a
figé les quelques lettres qui bougeaient encore d’une version de test 1.0.x à
l’autre. Les versions suivantes figurent dans l’historique des versions de la
disposition.

## Deux noms avant Ergopti

Le nom Optim7 n’a pas duré. À un certain stade, il est devenu évident que la
disposition n’était plus une simple variante d’Optimot. Il lui fallait un nom bien à
elle.

Sur Discord, un utilisateur nommé **Zigmund** a longtemps cherché avec moi un
nom aussi bien trouvé que celui d’Optimot. C’est grâce à sa suggestion que
**HyperTexte** a d’abord été retenu.

Ce choix s’est révélé mauvais par la suite, car le mot était déjà utilisé sur de
nombreux sites. Ce n’est pas étonnant, avec toutes les pages en français qui parlent
de « lien hypertexte ». Il devenait difficile de découvrir la disposition, notamment
avec un moteur de recherche : le site de présentation n’apparaissait même pas sur la
première page de résultats.

Environ un mois après la sortie publique de la disposition (la version 1.1, en
octobre 2024 d’après l’historique des versions), HyperTexte a été renommée
**Ergopti**, son nom définitif.

Ce nom reflète à la fois l’ergonomie et l’optimisation de la disposition, et la
lettre O fait le lien entre les deux : ergo[nomie] et opti[misation]. Les deux mots
ont d’ailleurs les mêmes racines en anglais. Le nom est aussi court, d’une longueur
idéale de 7 lettres, et peu présent en ligne. Une fois qu’il a été trouvé, le nom de
domaine [ergopti.fr](https://ergopti.fr) a été réservé dans la foulée.

## Pour comparer soi-même

[Comparer les dispositions, dans Ergopti Lab](page:lab-compare) met Ergopti, le bépo
et Optimot côte à côte sur un même texte. Chaque disposition fait ses propres
compromis : l’analyseur les montre, mais ne désigne pas de vainqueur.

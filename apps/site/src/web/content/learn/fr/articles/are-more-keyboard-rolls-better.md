---
type: article
slug: are-more-keyboard-rolls-better
locale: fr
translates: none
title: 'Roulements au clavier : faut-il en chercher le plus possible ?'
summary: Un roulement, ce sont deux touches tapées à la suite par deux doigts de la même main. L’AZERTY en compte plus que le bépo ou Ergopti, sans être plus agréable, car la plupart obligent à changer de rangée ou à s’étirer. Mieux vaut chercher de bons roulements que beaucoup de roulements.
description: Ce qu’est un roulement au clavier, ce qui en fait un bon, combien en compte chaque disposition, et comment en placer de meilleurs, mesures à l’appui.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson et Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Université Aalto
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - roll
  - inward-roll
  - redirect
  - row-jump
  - alternation
related:
  - article:rolls-or-alternation
  - article:why-put-the-vowels-on-one-side
  - article:redirects-and-bad-redirects-sturdy
  - article:typing-metrics-explained
keywords:
  - roulement clavier
  - roulements ergo-l
  - roulement vers l’intérieur
  - disposition de clavier roulements
pages:
  - lab-compare
  - lab-optimise
---

Tapoter une table du petit doigt vers l’index, c’est faire un [roulement](term:roll). Au clavier, le geste
est le même. Sur un AZERTY, le début de « sera » enchaîne S, E et R sous trois doigts voisins de la
main gauche, sans qu’aucun n’attende l’autre. Puis vient le A, et la main doit repartir en arrière.

## Pourquoi aime-t-on les roulements ?

Parce que les doigts se chevauchent. Le second appuie avant que le premier soit remonté, et les deux
frappes ne font presque qu’un geste. L’étude de 2018 sur 136 millions de frappes observe ce chevauchement
sur 40 à 70 % des touches chez les personnes les plus rapides. Il est d’ailleurs fortement lié à la
vitesse. Il se produit aussi d’une main à l’autre, si bien que cela ne prouve rien en faveur des seuls
roulements.

Beaucoup préfèrent les [roulements vers l’intérieur](term:inward-roll), du petit doigt vers l’index.
C’est une préférence répandue, pas une loi mesurée.

## Une disposition qui roule plus est-elle meilleure ?

Non, et l’AZERTY le montre bien.

| Disposition | Roulements                                 | Dont roulements à plat                      | Redirections                                       |
| ----------- | ------------------------------------------ | ------------------------------------------- | -------------------------------------------------- |
| AZERTY      | {{data:rolls.azerty.fr_wikipedia_1m.all}}  | {{data:rolls.azerty.fr_wikipedia_1m.flat}}  | {{data:analysis.azerty.redirect.fr_wikipedia_1m}}  |
| Bépo        | {{data:rolls.bepo.fr_wikipedia_1m.all}}    | {{data:rolls.bepo.fr_wikipedia_1m.flat}}    | {{data:analysis.bepo.redirect.fr_wikipedia_1m}}    |
| Optimot     | {{data:rolls.optimot.fr_wikipedia_1m.all}} | {{data:rolls.optimot.fr_wikipedia_1m.flat}} | {{data:analysis.optimot.redirect.fr_wikipedia_1m}} |
| Ergopti     | {{data:rolls.ergopti.fr_wikipedia_1m.all}} | {{data:rolls.ergopti.fr_wikipedia_1m.flat}} | {{data:analysis.ergopti.redirect.fr_wikipedia_1m}} |
| Ergo-L      | {{data:rolls.ergol.fr_wikipedia_1m.all}}   | {{data:rolls.ergol.fr_wikipedia_1m.flat}}   | {{data:analysis.ergol.redirect.fr_wikipedia_1m}}   |

Les deux premières colonnes sont des parts de toutes les paires de touches, sur un million de phrases de
Wikipédia en français. Un roulement est compté « à plat » quand les deux touches sont sur la même rangée,
sans étirement vers le centre et sans réunir l’auriculaire et l’annulaire.

L’AZERTY roule presque autant qu’Ergo-L, mais près des trois quarts de ses roulements ne sont pas à plat. Le plus
fréquent, « es », descend d’une rangée. Plus de la moitié de ceux d’Ergo-L sont à plat, et aucune autre disposition du tableau n’en offre autant.

## Quel est le prix des roulements ?

Il se lit dans la dernière colonne. Une [redirection](term:redirect) oblige la main à changer de sens au milieu de trois
lettres, comme dans « sera » avec l’AZERTY. Plus une disposition garde de lettres sur une même main, plus
elle roule, et plus elle risque ces demi-tours.

Le bépo, Optimot et Ergopti roulent moins, parce qu’ils [réunissent les
voyelles](article:why-put-the-vowels-on-one-side) d’un seul côté. En échange, ils n’ont presque plus de
redirections. Ergo-L accepte l’inverse. Aucune mesure sérieuse ne départage ces deux familles : le
[débat](article:rolls-or-alternation) est ancien, et les données restent rares.

## Qu’est-ce qui fait un bon roulement ?

1. **Deux touches de la même rangée**, ou un doigt long sur la rangée du haut.
2. **Des doigts forts** : l’index, le majeur et l’annulaire plutôt que l’auriculaire.
3. **Pas d’étirement** vers les colonnes du centre.
4. **Un changement de main juste après.** Quand l’autre main prend le relais, il n’y a pas de redirection.

Le premier critère est strict, et changer de rangée n’est pas toujours désagréable. Il a surtout
l’avantage de compter de la même façon pour tout le monde.

## Comment placer de meilleurs roulements ?

1. **Partir des paires que la langue impose.** En français, NT, ST, TR et NS sont les paires de consonnes
   les plus courantes. Avec une main pour les consonnes, elles rouleront de toute façon.
2. **Donner la rangée de repos à ces lettres.** C’est là que les roulements restent à plat.
3. **Ordonner les lettres d’une main** pour que les paires fréquentes aillent vers l’index, dans la mesure
   du possible.
4. **Vérifier que les gains ne cachent rien** : des suites d’un même doigt, ou [bigrammes de même doigt](term:same-finger-bigram), un auriculaire surchargé, des
   redirections.

Le [Comparer](page:lab-compare) du Lab donne toutes ces mesures pour n’importe quelle disposition.
L’[Optimiser](page:lab-optimise) permet de régler le poids de chacune.

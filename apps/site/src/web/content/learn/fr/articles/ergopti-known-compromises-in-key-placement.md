---
type: article
slug: ergopti-known-compromises-in-key-placement
locale: fr
translates: '82a464bdcb70'
title: 'Ergopti : ses compromis assumés, place des touches et même doigt'
summary: L’auteur d’Ergopti dresse lui-même la liste de ses points faibles. K est loin sur un clavier ISO, Q et Z étirent l’auriculaire, J et W ont des places que d’autres lettres pourraient réclamer. Un même doigt tape encore CT, PT et, en anglais, EO et OE. Ergopti+ résout ces paires.
description: Ce que l’auteur d’Ergopti présente comme des compromis, la place de K, Q, Z, J, W, À et È, et les bigrammes de même doigt qui restent.
keywords:
  - ergopti défauts
  - ergopti avis
  - sfb ergopti
  - bigrammes de même doigt ergopti
  - ergopti autocritiques
  - compromis disposition de clavier
---

L’ancien site d’Ergopti avait une page intitulée « Autocritiques ». Elle commençait par
un aveu : on ne peut pas maximiser plusieurs critères à la fois. Ergopti est meilleure
que la plupart des dispositions sur de nombreux points, mais elle est loin d’être
parfaite. Créer une disposition est une affaire de compromis, et il a fallu faire des
choix pour pousser chaque critère sans trop abîmer les autres.

Parfois, tous les emplacements sont mauvais pour une touche, et il faut choisir le moins
pire. Ergopti a donc des défauts, dont la page recensait les principaux. Cet article
réunit ceux qui concernent **la place des touches**, et les paires qu’un même doigt tape
encore. Le plus visible, le E sur le majeur, a son propre article : [Pourquoi Ergopti
place le E sur le majeur](article:why-ergopti-puts-e-where-it-is).

## Des distances qui ne sont pas idéales

### Le K est loin sur un clavier ISO

Le K est très rare en français et peu fréquent en anglais. Il n’en est pas moins
assez loin sur un [clavier ISO](term:iso-keyboard), en plein milieu du clavier,
alors que l’anglais l’emploie dans des paires comme SK et CK. Le problème s’atténue
sur un clavier de type ErgoDox, en particulier sur les claviers concaves comme le
Kinesis Advantage ou le Glove80.

### Le Q et le Z étirent l’auriculaire

Le Q et le Z pourraient aussi être critiqués, car ils obligent à étendre
l’auriculaire droit : ils sont sur une autre colonne que sa colonne de repos. Mais
le Z est très rare, et le raccourci Ctrl + Z peut se faire de la main gauche. Cela
ne pose donc pas vraiment de problème.

### Le J peut sembler trop bien placé

Certains diront que le J est trop bien loti. L’une des lettres les plus rares, en
français comme en anglais, occupe un excellent emplacement sous l’index gauche.

Si le J est là, c’est en vue d’[Ergopti+](article:what-ergopti-plus-adds), pensée dès le
début comme une extension de la disposition. Grâce à cette place du J, on ajoute
facilement de nouvelles fonctions à la disposition, et l’on n’y perd rien. Nul
besoin d’en créer une toute nouvelle pour en profiter.

Si la touche magique ★ d’Ergopti+ a pris cet emplacement, c’est aussi parce qu’il
est sur la colonne du U. Quand elle sert de
[touche de répétition](term:repeat-key), cela évite le plus possible de
[bigrammes de même doigt](term:same-finger-bigram), car une consonne double est
très rarement suivie d’un U.

## Une alternance des mains qui n’est pas maximale

En théorie, le W devrait être du côté droit du clavier. Il côtoie souvent une
voyelle, or les voyelles d’Ergopti sont à gauche, et une lettre voisine des
voyelles a sa place sur l’autre main pour favoriser
l’[alternance](term:alternation).

Mais sous l’index gauche, le W profite d’un excellent emplacement sans ajouter le
moindre bigramme de même doigt. Les doigts ont moins de distance à parcourir, et
l’anglais y gagne des [roulements](term:roll) très confortables, notamment avec le
O : WO et OW.

## Quelques places qui manquent de logique

Le À était auparavant au-dessus du A, et le È en dessous du E. C’était logique : le
A avec le A, le E avec le E. En plus, AltGr + È donnait `\`, en miroir d’AltGr + É
qui donne `/`, tandis qu’AltGr + À donnait `` ` ``.

Depuis, le À et le È ont été intervertis. Ergopti+ se sert beaucoup du À, et il
fallait donc le mettre sous un doigt fort plutôt que sur l’auriculaire. Les
symboles en [AltGr](term:altgr), eux, n’ont pas bougé, car `\` sert plus souvent
que `` ` ``, en particulier en LaTeX. Résultat : sur ces deux touches, les
caractères en AltGr sont placés de façon moins logique.

## Les bigrammes de même doigt qui restent

Toutes les dispositions ont des [bigrammes de même doigt](term:same-finger-bigram) :
la question est de savoir lesquels. L’auteur énumère ceux que garde Ergopti seule.
Leur part mesurée est de {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} sur
l’échantillon de Wikipédia en français et de
{{data:analysis.ergopti.sfb.en_wikipedia_1m}} sur celui en anglais. La façon de les
compter est expliquée dans [Comment l’analyseur d’Ergopti compte les SFB et les
SFS](article:how-we-measure-sfb).

### CT, le moins pire des choix pour C

CT engendre beaucoup de SFB. Mais C forme de toute manière un SFB avec l’une des
quatre consonnes de la [rangée de repos](term:home-row) droite : c’est inévitable. CT
est l’une des combinaisons les moins pires, car en fréquence d’apparition, les quatre
paires se classent ainsi : **NC > CR > CT > SC**.

### PT, dans le mot « optimisée »

PT se tape aussi avec un seul doigt. Comme le dit l’auteur, il est triste de penser
que pour quelqu’un qui utilise une disposition o**pt**imisée, l’écriture même de ce
mot ne l’est pas.

### EO et OE en anglais

EO et OE n’existent pas en français. Ils sont en revanche assez fréquents en anglais,
comme dans <span lang="en">people</span> et <span lang="en">does</span>.

### Avec Ergopti+, ils disparaissent

Tous ces SFB sont résolus par [Ergopti+](article:what-ergopti-plus-adds), y compris de
plus rares qui ne sont pas cités ici. C’est ce que rendent possible sa touche de
répétition ★ et sa touche virgule.

## De quoi se faire sa propre idée

Tout cela reste le jugement de l’auteur. Pour le confronter à des mesures, la
[page de comparaison d’Ergopti](page:ergopti-benchmarks) la place à côté d’autres
dispositions, sur les mêmes textes.

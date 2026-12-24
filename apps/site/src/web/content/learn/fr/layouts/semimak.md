---
type: layout
slug: semimak
locale: fr
translates: '90399f2c1ad0'
title: 'Semimak : origine, idée, forces et faiblesses'
layout: Semimak
summary: Semimak est une disposition de clavier pour l’anglais, publiée par semilin en 2021. Un programme a placé ses lettres pour que les doigts bougent lentement, même quand le même doigt revient après une autre lettre.
description: D’où vient la disposition Semimak, ce que semilin a demandé à un programme de réduire, ce qu’elle fait bien et les limites décrites par son auteur.
---

## D’où elle vient

Semimak est publiée le 1er juillet 2021 par semilin, qui signe aussi semi. Un
tournoi d’apprentissage l’accompagne, et plus de 200 personnes y participent.

semilin trouvait « assez superficielle »{en: somewhat superficial} la façon
habituelle de juger les dispositions. Elle compte combien de fois un doigt tape
[deux lettres de suite](term:same-finger-bigram), mais traite tous ces cas de la
même façon. Pour essayer d’autres idées, semilin écrit un programme nommé
genkey, qui produit ensuite Semimak. Une version révisée, Semimak JQ, paraît
environ deux mois après la première.

## L’idée

Le but est de réduire la vitesse moyenne à laquelle les doigts doivent bouger.
Trois choix en découlent :

- Le programme compte aussi un doigt qui revient
  [après une autre lettre](term:same-finger-skipgram). Une lettre entre les deux
  divise le poids par deux, deux lettres le divisent par quatre.
- Les longs mouvements coûtent bien plus que les courts, et les mouvements sur
  le côté coûtent un supplément.
- Chaque doigt a son propre poids. semilin l’a tiré de tests de vitesse sur ses
  propres doigts.

Avec ce programme, la main devait souvent
[changer de sens](term:redirect) au milieu d’une suite. semilin a donc échangé
des colonnes à la main. Les deux mains alternent ainsi davantage.

## Ce qu’elle fait bien

- GalileoBlues, à l’origine d’une autre disposition, annonce 0,798 % de suites
  tapées par un même doigt pour Semimak JQ, sur un ensemble de textes nommé
  Shai.
- Semimak JQ déplace trois touches pour faciliter des contractions anglaises
  comme `you're` et `I'll`.
- semilin a annoncé y avoir atteint 200 mots par minute en 2022.

## Ce qu’elle coûte

- Les annulaires travaillent beaucoup : `L` et `R` partagent le gauche, `O` et
  `A` le droit. Beaucoup de gens ont eu du mal, et semilin y voit « le plus gros
  oubli »{en: biggest oversight}.
- L’index droit bouge plus que tout autre doigt, ce qui a gêné certaines
  personnes.
- La disposition est modelée sur les mains de semilin, aux annulaires et
  auriculaires forts. semilin prévient qu’elle peut ne pas convenir à la plupart
  des gens.
- Une bonne note prouve peu ici. semilin rappelle qu’un programme favorise
  toujours une disposition faite pour ses propres mesures.

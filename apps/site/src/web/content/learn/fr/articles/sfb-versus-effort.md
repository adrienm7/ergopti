---
type: article
slug: sfb-versus-effort
locale: fr
translates: 'd05129440a72'
title: 'SFB ou effort : deux façons de dire « difficile à taper »'
summary: Certains outils jugent une disposition difficile quand les doigts vont loin ou sont faibles, d’autres quand un même doigt tape deux touches de suite. Halmak et BEAKL ont gagné avec le premier type de modèle et perdent avec le second. Cet article explique chaque modèle et la raison de leur désaccord.
description: Comment les modèles d’effort (carpalx, BEAKL, Halmak) et les mesures de même doigt (SFB, SFS) jugent les dispositions, et pourquoi leurs classements diffèrent.
keywords:
  - sfb clavier définition
  - modèle d’effort clavier
  - carpalx
  - disposition beakl
  - disposition halmak
  - bigramme de même doigt
  - comparer des dispositions de clavier
---

« Difficile à taper » : l’expression paraît simple, mais elle ne l’est pas. Une famille
d’outils regarde quelle distance parcourent les doigts et si ceux qui travaillent sont
faibles. Une autre regarde combien de fois un même doigt doit taper deux touches
différentes de suite. Une disposition peut très bien réussir sur la première question et
échouer sur la seconde ; Halmak et BEAKL en sont les exemples les plus nets. Voici
comment marche chaque modèle, avec les mots de ses auteurs.

## Deux questions derrière un seul mot

Un **modèle d’effort** donne un coût à chaque touche. Celles qui sont loin de la
[rangée de repos](term:home-row) ou sous l’auriculaire coûtent plus cher, et certains
modèles ajoutent un coût pour les enchaînements malcommodes. La note de la disposition
est le coût total de la frappe d’un texte. Le glossaire a une page sur le
[modèle d’effort](term:effort-model).

Une **mesure de même doigt** compte des événements. Un [bigramme de même
doigt](term:same-finger-bigram) (SFB) est une suite de deux touches différentes tapées
par le même doigt, comme `ed` avec le majeur gauche en QWERTY. Un [skipgramme de même
doigt](term:same-finger-skipgram) (SFS) est la même chose avec une touche entre les
deux. Ces mesures s’intéressent peu à la distance : ce qui compte pour elles, c’est que
le doigt doit faire deux choses coup sur coup.

Les deux idées se recoupent, car la plupart des modèles d’effort ajoutent une pénalité
pour les mouvements d’un même doigt. Mais tout dépend du poids de cette pénalité, comme
la suite le montre.

## Carpalx : base, pénalité et enchaînement

[Carpalx](https://mk.bcgsc.ca/carpalx/?typing_effort), de Martin Krzywinski, est le
modèle d’effort classique. Il retire les espaces, découpe le texte en groupes de trois
lettres qui se chevauchent (des triades) et additionne trois parties pour chacun :

1. **L’effort de base** est la distance que parcourt le doigt jusqu’à chaque touche.
2. **La pénalité** est un coût supplémentaire selon la main, la rangée et le doigt. Avec
   les paramètres par défaut, la pénalité de doigt est de 1 pour l’auriculaire, de 0,5
   pour l’annulaire et de 0 pour l’index et le majeur. La rangée du bas coûte plus cher
   que celle du haut.
3. **L’enchaînement** décrit la façon dont les trois touches se suivent : l’alternance
   des mains, les changements de rangée et l’ordre des doigts. Pour les doigts, la
   meilleure classe est celle où ils sont « tous différents, dans un ordre monotone
   »{en: all different, monotonic}. La classe 5 est « même doigt, touche répétée
   »{en: same finger, key repeat}, et la classe 7, la pire, « même doigt, sans
   répétition de touche »{en: same finger, no key repeat}.

Carpalx voit donc bien les mouvements d’un même doigt. Ils ne sont cependant qu’une
partie d’un seul terme, mêlée à des coûts de distance et de rangée. L’auteur ne s’en
cache pas : sa page qualifie les notes d’enchaînement de « très
subjectives »{en: very subjective}. Une disposition peut garder un bon nombre de SFB et
gagner quand même avec carpalx, si ses touches sont proches et ses doigts forts.

## BEAKL : une grille d’effort en trois versions

[BEAKL](https://deskthority.net/wiki/BEAKL), lancé par Xay Voong en 2016, repose sur une
grille qui donne un effort à chaque touche. Sa théorie annonce clairement ses objectifs.
La touche de repos de l’auriculaire est « extrêmement lente, faible et inconfortable à
taper »{en: extremely slow, weak, and uncomfortable to type}. Les lettres courantes ont
leur place dans un « bloc de repos » de neuf touches, sous l’annulaire, le majeur et
l’index. Chaque colonne d’auriculaire et chaque colonne intérieure d’index devrait
recevoir au plus 5 % des appuis. Enfin, les touches du bas de l’annulaire et de l’index
sont « extrêmement rapides »{en: extremely fast}, et il n’y a pas lieu de les éviter.

L’historique du fichier de cette grille, sur Deskthority, en conserve trois versions.
Elles ont été mises en ligne en mars 2016, octobre 2016 et octobre 2017. Voici leur main
gauche, de l’auriculaire à la colonne intérieure de l’index (plus le chiffre est bas,
plus la touche est facile) :

| Rangée | Mars 2016           | Octobre 2016    | Octobre 2017      |
| ------ | ------------------- | --------------- | ----------------- |
| Haut   | 0,9 0,1 0,1 0,1 0,3 | 9 1 1 1 5       | 12 1 1 1 5        |
| Repos  | 0,5 0 0 0 0,2       | 5 0,5 0,5 0,5 2 | 5 0,5 0,5 0,5 1,5 |
| Bas    | 0,7 0,2 0,4 0,2 0,5 | 9 2 3 1 5       | 7 2 5 1,5 7       |

Les deux grilles les plus récentes placent les colonnes de l’auriculaire et de
l’intérieur bien au-dessus du bloc de repos. La dernière a encore relevé certains coûts
et baissé d’autres. Pour l’auriculaire, la touche du haut est passée de 9 à 12, et celle
du bas de 9 à 7. D’après le wiki, les dispositions recommandées ont ensuite été
produites par un optimiseur appelé AdNW/Opt. Une telle grille récompense les lettres
fréquentes placées sous des doigts forts. Elle ne dit rien directement de deux lettres
qui tombent sur le même doigt.

## Halmak : combien de texte tient dans un budget

[Halmak](https://raw.githubusercontent.com/kaievns/halmak/master/README.md), de Nikolay
Nemshilov (2016), a été produite par un algorithme génétique dans le projet
`keyboard-genetics`. Parmi les objectifs, son README cite une faible distance pour les
doigts et un faible surcoût (<span lang="en">overhead</span>) des frappes de même doigt
et de même main. La conception doit aussi tenir compte de la force des doigts.

Le code montre ce que le score est vraiment. Le programme tape le texte touche par touche
et additionne l’effort de chacune jusqu’à un budget fixe (`EFFORT_LIMIT`, 3 000 000 dans
`config.js`). Le score est le nombre de caractères tapés avant que ce budget soit épuisé.
Des pénalités s’ajoutent en chemin. Quand une touche différente suit sur le même doigt,
le programme ajoute l’effort de la touche précédente plus un, multiplié par 10. Sur la
même main mais avec un autre doigt, il ajoute la même quantité multipliée par 1. Une
pénalité plus petite s’applique juste après un appui sur Maj. La distance parcourue par
les doigts est additionnée et affichée, mais elle n’entre pas dans le total qui classe les
dispositions.

Le README affirme que Halmak est 134 % plus efficace que QWERTY. Ce chiffre vient de
`keyboard-genetics` lui-même, sur un corpus d’articles en ligne qui n’a jamais été publié,
si bien que personne ne peut refaire le calcul. Il repose aussi sur l’idée que Halmak se
fait de l’efficacité, et ne se compare au chiffre d’aucun autre outil.

## Le retour vers les SFB et les SFS

Certains auteurs de dispositions ont déplacé le poids dans l’autre sens. C’est le cas de
semilin, à qui l’on doit [Semimak](https://www.semilin.dev/blog/semimak) (sortie en
2021). Pour semilin, le simple taux de SFB était « un peu superficiel »{en: somewhat
superficial}, car le doigt et la distance comptent. Son outil, genkey, note une vitesse
des doigts pondérée. Aux SFB s’ajoutent les skipgrammes, avec un poids qui diminue à
chaque touche intercalée. Le tout est rapporté à la distance et à la dextérité mesurée
de chaque doigt. Plus tard, semilin a écrit : « Il n’y a absolument aucune raison qu’une disposition ait plus de 2 % de SFB »{en: there is absolutely no reason for a
layout to have above 2% SFB} ([Qu’est-ce qui fait une bonne disposition
?](https://www.semilin.dev/blog/layout-quality)).

Les grilles d’effort ont eu leurs critiques, elles aussi. En 2021, stevep99, l’auteur de
Colemak Mod-DH, a écrit avoir « critiqué beaucoup des modèles existants »{en: critiqued
many of the existing models}. Il citait ceux de carpalx, de Workman et de BEAKL, et a
proposé sa propre grille ([forum de Colemak](https://forum.colemak.com/post/23833/)).

Aucun des deux camps n’a simplement raison. Une grille d’effort est une supposition sur
les mains, souvent celles d’une seule personne. Un compte de SFB ignore la distance et la
force des doigts, à moins d’y ajouter des poids, et il redevient alors un modèle d’effort.

## Les mêmes dispositions face aux deux questions

Voici les mêmes dispositions, mesurées par notre analyseur sur le même échantillon de
Wikipédia en anglais. Notre analyseur n’a pas de grille d’effort par touche : c’est donc
la distance parcourue qui représente ici le côté de l’effort. Chaque colonne se lit à
part, car chacune répond à une question différente.

| Disposition | SFB                                           | SFS                                           | Distance par caractère (mm)                        |
| ----------- | --------------------------------------------- | --------------------------------------------- | -------------------------------------------------- |
| QWERTY      | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}  | {{data:analysis.qwerty.sfs.en_wikipedia_1m}}  | {{data:analysis.qwerty.distance.en_wikipedia_1m}}  |
| Dvorak      | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}  | {{data:analysis.dvorak.sfs.en_wikipedia_1m}}  | {{data:analysis.dvorak.distance.en_wikipedia_1m}}  |
| Colemak     | {{data:analysis.colemak.sfb.en_wikipedia_1m}} | {{data:analysis.colemak.sfs.en_wikipedia_1m}} | {{data:analysis.colemak.distance.en_wikipedia_1m}} |
| Workman     | {{data:analysis.workman.sfb.en_wikipedia_1m}} | {{data:analysis.workman.sfs.en_wikipedia_1m}} | {{data:analysis.workman.distance.en_wikipedia_1m}} |
| Ergopti     | {{data:analysis.ergopti.sfb.en_wikipedia_1m}} | {{data:analysis.ergopti.sfs.en_wikipedia_1m}} | {{data:analysis.ergopti.distance.en_wikipedia_1m}} |

Halmak 2.2 et BEAKL 15 sont aussi dans la bibliothèque de l’analyseur. BEAKL a été
conçue pour des claviers à touches de pouce et à couches supplémentaires, et Halmak pour
un clavier standard. Il faut donc les comparer sur le clavier pour lequel elles ont été
faites. La comparaison peut être refaite sur d’autres claviers dans [le comparateur
d’Ergopti Lab](page:lab-compare). La façon dont il compte les SFB est décrite dans
[Comment l’analyseur d’Ergopti compte les SFB et les SFS](article:how-we-measure-sfb).
Quant au passage de plusieurs mesures à une seule note, il est expliqué dans [Comment
Ergopti note une disposition de clavier](article:how-ergopti-scores-a-layout).

## Ce qu’il faut retenir

- L’effort et le même doigt sont deux questions différentes. Une disposition réglée sur
  l’une peut donner de mauvais résultats sur l’autre.
- Carpalx mêle la distance, des pénalités de doigt et de rangée et un terme
  d’enchaînement, dont les notes sont, selon le mot de l’auteur, subjectives.
- La grille de BEAKL évite les colonnes de l’auriculaire et de l’intérieur, et ses trois
  versions montrent combien quelques coûts peuvent bouger.
- Le score de Halmak est la quantité de texte tapée dans un budget d’effort ; son
  « +134 % » ne vaut que pour ce modèle et pour un corpus privé.
- L’auteur de Semimak pondère les mouvements d’un même doigt, avec ou sans touche entre
  les deux, selon la distance et la vitesse du doigt.
- Avant de comparer un score à un autre, il faut connaître sa définition, son corpus et
  l’outil qui l’a produit.

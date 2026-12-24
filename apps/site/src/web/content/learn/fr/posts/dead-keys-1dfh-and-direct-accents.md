---
type: post
slug: dead-keys-1dfh-and-direct-accents
locale: fr
translates: '1af45e9a7262'
title: Touches mortes, 1DFH et accents directs pour le français
summary: Les dispositions françaises donnent accès à é, è, à, ê et ç de trois grandes façons. Le bépo et Optimot mêlent touches directes, touches mortes et AltGr. Ergo-L confie tous les accents à une touche morte pour garder chaque lettre à une touche du repos. Ergopti leur donne leurs propres touches. Chaque choix a son prix.
description: Comment le bépo, Optimot, Ergo-L et Ergopti donnent accès aux accents du français, et ce que coûtent touches mortes, AltGr et touches directes.
keywords:
  - touche morte clavier français
  - 1dfh clavier
  - disposition 1dfh
  - touche morte ergo-l
  - touches mortes bépo
  - accents en accès direct clavier
  - taper les accents avec altgr
---

Écrire en français demande des é, des è, des à, des ê et des ç à longueur de journée. Or
un clavier n’a qu’un nombre limité de touches à portée des doigts. Les dispositions
françaises s’en sortent de trois grandes façons : des touches directes, un modificateur
comme AltGr, ou une touche morte pressée avant la lettre. Aucune n’est gratuite. Voici
ce que chacune coûte en appuis, en mouvements d’un même doigt et en apprentissage.

## Trois outils pour un même problème

- Une **touche directe** écrit la lettre accentuée en un seul appui. C’est le plus
  simple, mais elle occupe un emplacement à elle seule.
- Une **couche [AltGr](term:altgr)** place la lettre sur une touche déjà utilisée,
  que l’on presse pendant que le pouce droit maintient AltGr. Le prix est une
  touche maintenue, et non un appui de plus.
- Une **[touche morte](term:dead-key)** n’écrit rien toute seule, mais modifie la
  touche suivante : l’accent circonflexe mort suivi de `e` donne ê. Chaque lettre
  accentuée demande donc un appui de plus, mais une seule touche morte peut servir
  à beaucoup de lettres.

La [touche Compose](term:compose-key) est une cousine de la touche morte : elle
s’utilise avec une courte séquence, comme Compose, `'`, `e`. Elle vient du système
d’exploitation ou d’un outil complémentaire plus que de la disposition, et c’est surtout
sur Linux qu’elle est utilisée ([Wikipédia](https://en.wikipedia.org/wiki/Compose_key)).

::demo{name="dead-key-demo"}

## Le bépo : des touches directes, puis des touches mortes

Le bépo donne leur propre touche aux lettres accentuées fréquentes, é, è, à et ê,
ainsi qu’au ç. Pour tout le reste, il dispose d’un grand nombre de touches mortes.
Seul l’accent circonflexe est en accès direct ; beaucoup d’autres se trouvent sur
AltGr et AltGr+Maj, et certaines s’obtiennent en appuyant deux fois sur une touche
morte ([Touches mortes](https://bepo.fr/wiki/Touches_mortes)).

Ses concepteurs expliquent pourquoi AltGr passe avant les touches mortes pour de
nombreux caractères. Cette touche existe sur tous les claviers et se presse avec le
pouce droit, qui est un doigt fort. Contrairement à une touche morte, elle n’ajoute pas
de frappe ([présentation du bépo](https://bepo.fr/wiki/Pr%C3%A9sentation)). C’est ainsi
que le bépo place œ sur AltGr + o et ù sur AltGr + u.

## Optimot : une touche morte à plusieurs tables

[Optimot](term:optimot) garde é, è et à en accès direct et donne sa propre touche au ç
sur les claviers ISO. Son idée centrale est la touche `^`. Un appui ouvre une table qui
contient les lettres à accent circonflexe, les ñ ¿ ¡ de l’espagnol, des symboles de
programmation et les chiffres en exposant. Deux appuis ouvrent la table du tréma, où se
trouvent aussi des lettres comme å æ œ ø ß. L’accent circonflexe est la seule touche
morte qui se passe d’Alt ; les autres sont derrière AltGr (Option sur un Mac) ([Optimot,
touches mortes](https://optimot.fr/touches-mortes.html)).

Ce double appui est astucieux : un même emplacement donne accès à deux familles de
caractères, et c’est la plus rare qui coûte un appui de plus.

## Ergo-L : une touche morte, et chaque lettre à une touche du repos

[Ergo-L](term:ergo-l) prend le chemin inverse. Ses auteurs suivent une règle qu’ils
appellent **1DFH** : aucun doigt ne s’éloigne de plus d’une touche de sa position de
repos. La disposition n’a que six colonnes par main, et ses lettres tiennent dans un
bloc de trois sur dix. Il ne reste donc plus de place pour des lettres accentuées en
accès direct. Tous les accents du français passent ainsi par une seule touche morte, ★
([présentation d’Ergo-L](https://ergol.org/presentation/)) :

- ★ suivi d’une lettre donne à, è, ù, ç ou œ ;
- ★ suivi de s donne é (c’est la touche à gauche du e) ;
- ★ suivi d’une touche intérieure ou du haut donne les lettres à accent
  circonflexe ;
- ★ pressé deux fois est un tréma mort, et ★ suivi d’Espace donne l’apostrophe
  typographique.

Le site ne cache pas le prix : de 2,5 % à 4,0 % de frappes en plus pour un texte
français. Ses auteurs le jugent négligeable au regard du confort gagné. En échange, la
disposition convient à tous les claviers, des plus compacts aux plus complets. Ils ont
aussi placé ★ sur la main opposée à E, A et C, les lettres les plus souvent accentuées
en français. La touche morte et la lettre font ainsi alterner les mains au lieu de
tomber sur un même doigt.

## Ergopti : des touches réservées aux accents

[Ergopti](page:ergopti) donne à é, è, à et ê leurs propres touches sur la couche de
base, et place ç sur AltGr + c, avec sa lettre de base. Deux touches mortes, `^` et
`¨`, occupent une septième colonne à droite pour les accents plus rares.

Le prix à payer, c’est la place. La page d’autocritique d’Ergopti le dit sans
détour : la disposition n’est pas 1DFH. Avec les lettres accentuées du français en
accès direct, il y a trop de touches à placer par rapport à l’espace disponible, et
le 1DFH devient impossible. Ergo-L, ajoute la page, est 1DFH « au prix d’une touche
morte »{fr: at the price of a dead key} pour les accents, donc avec plus de frappes
pour les mots accentués. Ergopti ne convient donc pas bien aux
[claviers très compacts](term:compact-keyboard).

## Ce que coûte chaque choix

| Solution                                        | Appuis pour é                  | Risque de même doigt                                                                 | Apprentissage                           |
| ----------------------------------------------- | ------------------------------ | ------------------------------------------------------------------------------------ | --------------------------------------- |
| Touche directe (bépo, Optimot, Ergopti)         | 1                              | Celui de n’importe quelle lettre : tout dépend de sa place                           | Une touche de plus à apprendre          |
| AltGr (œ en bépo, ç en Ergopti)                 | 1, avec AltGr maintenu         | Faible : c’est le pouce qui maintient AltGr                                          | Facile à retenir avec la lettre de base |
| Une seule touche morte (★ d’Ergo-L)             | 2                              | La touche morte et la lettre pourraient tomber sur le même doigt : leur place compte | Une seule règle pour tous les accents   |
| Touche morte à plusieurs tables (`^` d’Optimot) | 2, ou 3 pour la deuxième table | Le même que ci-dessus                                                                | Des tables à apprendre                  |

Les touches mortes changent aussi ce que compte un analyseur. Le glossaire d’Ergo-L
note que le taux de répétition d’une même touche peut monter avec leur usage
([glossaire d’Ergo-L](https://ergol.org/ressources/glossaire/)), puisque presser
deux fois ★ est une répétition. Un analyseur équitable doit compter l’appui sur la
touche morte comme un vrai appui, sans quoi il flatte les dispositions qui en
utilisent.

C’est ce que fait le nôtre, qui tape chaque touche morte, chaque Maj et chaque
AltGr. Voici ce qu’il mesure sur l’échantillon de Wikipédia en français :

| Disposition | Appuis sur une touche morte                              | AltGr maintenu                                        | SFB                                           | Compatibilité avec les claviers compacts              |
| ----------- | -------------------------------------------------------- | ----------------------------------------------------- | --------------------------------------------- | ----------------------------------------------------- |
| Bépo        | {{data:analysis.bepo.dead_key_usage.fr_wikipedia_1m}}    | {{data:analysis.bepo.altgr_usage.fr_wikipedia_1m}}    | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}    | {{data:analysis.bepo.compact_fit.fr_wikipedia_1m}}    |
| Optimot     | {{data:analysis.optimot.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.optimot.altgr_usage.fr_wikipedia_1m}} | {{data:analysis.optimot.sfb.fr_wikipedia_1m}} | {{data:analysis.optimot.compact_fit.fr_wikipedia_1m}} |
| Ergo-L      | {{data:analysis.ergol.dead_key_usage.fr_wikipedia_1m}}   | {{data:analysis.ergol.altgr_usage.fr_wikipedia_1m}}   | {{data:analysis.ergol.sfb.fr_wikipedia_1m}}   | {{data:analysis.ergol.compact_fit.fr_wikipedia_1m}}   |
| Ergopti     | {{data:analysis.ergopti.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.ergopti.altgr_usage.fr_wikipedia_1m}} | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} | {{data:analysis.ergopti.compact_fit.fr_wikipedia_1m}} |

Les SFB sont les bigrammes de même doigt : deux touches différentes tapées à la suite
par le même doigt. La dernière colonne est notre mesure `compact_fit`, la part du texte
que l’on peut encore taper quand il manque les touches absentes des petits claviers. Ces
chiffres viennent de notre analyseur et de notre échantillon. Ceux d’Ergo-L viennent de
son propre analyseur et de son propre corpus, si bien que les deux ne se comparent pas
directement. La façon dont les SFB sont comptés ici est expliquée dans [Comment
l’analyseur d’Ergopti compte les SFB et les SFS](post:how-we-measure-sfb).

## Laquelle choisir ?

Tout dépend du clavier et des textes à écrire :

1. **Sur un clavier complet ou ISO, surtout en français**, les accents directs
   épargnent des appuis à chaque mot accentué.
2. **Sur un clavier compact ou en deux parties, avec peu de touches**, une seule
   touche morte garde toutes les lettres à portée, comme le montre Ergo-L.
3. **Pour écrire dans plusieurs langues ou taper beaucoup de symboles**, mieux vaut des
   touches mortes à plusieurs tables, comme celles d’Optimot ou du bépo. Quelques
   touches donnent alors accès à de nombreux caractères.

Le plus parlant est de les essayer sur ses propres textes, en
[comparant les dispositions dans Ergopti Lab](page:lab-compare).

## Ce qu’il faut retenir

- Les touches directes coûtent de la place, AltGr occupe un pouce, et les touches
  mortes demandent un appui de plus par lettre.
- Le bépo et Optimot associent des touches directes à de nombreuses touches mortes.
  Ergo-L n’en utilise qu’une, pour que chaque lettre reste à une touche du repos
  (1DFH). Ergopti donne aux accents leurs propres touches et n’est pas 1DFH.
- Les auteurs d’Ergo-L estiment eux-mêmes le prix de leur choix entre 2,5 % et 4,0 %
  de frappes en plus en français.
- Un analyseur doit compter les appuis sur les touches mortes, sans quoi ses
  chiffres les avantagent.
